"""Parsers for the official list files. Standard library only.

Each parser returns (published, entries): the publication date as YYYY-MM-DD
and a list of Entry. Entries keep only what screening needs: names and
aliases, kind, dates of birth (as year ranges, with the exact date when one is
given), nationalities (as ISO codes) and listed digital-currency addresses.
Each parser checks the file's root element and refuses a file it does not know.
"""
import re
import subprocess
import unicodedata
import xml.etree.ElementTree as ET
from dataclasses import dataclass, field

from . import countries

MONTHS = {m: i + 1 for i, m in enumerate(
    ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"])}
APPROX = 2  # years either side of an approximate ("circa", "approximately") year


@dataclass
class Entry:
    list: str
    ref: str
    kind: str = "unknown"          # person | entity | unknown
    names: list = field(default_factory=list)
    dobs: list = field(default_factory=list)   # (year_from, year_to, "YYYY-MM-DD" or "")
    nationalities: list = field(default_factory=list)  # as published, for the memo
    nat_codes: set = field(default_factory=set)        # ISO 3166 alpha-2, for the check
    addresses: list = field(default_factory=list)  # (currency, address)
    # Entities: the countries of their listed addresses and registrations,
    # read for the strong rule (agent review 4, I1); persons keep nat_codes.
    countries: set = field(default_factory=set)       # ISO 3166 alpha-2
    family: str = ""               # UAE list: the family-name cell of the row

    def add_name(self, n):
        n = " ".join((n or "").split())
        if n and n not in self.names:
            self.names.append(n)

    def add_nationality(self, name, iso=""):
        name = (name or "").strip()
        if name and name not in self.nationalities:
            self.nationalities.append(name)
        c = (iso or "").strip().upper() or countries.code(name)
        if c:
            self.nat_codes.add(c)

    def add_country(self, name, iso=""):
        """A listed country of an entity (an address or a registration). An
        unknown code ("00") or name is skipped."""
        c = (iso or "").strip().upper()
        if not re.fullmatch(r"[A-Z]{2}", c):  # "00" (unknown) is not a code
            c = countries.code((name or "").strip())
        if c:
            self.countries.add(c)


class UnknownFormat(ValueError):
    pass


def _local(tag):
    return tag.rsplit("}", 1)[-1]


def _text(el, name):
    for c in el:
        if _local(c.tag) == name:
            return (c.text or "").strip()
    return ""


def _children(el, name):
    return [c for c in el if _local(c.tag) == name]


def _root_is(path, expected):
    for _, el in ET.iterparse(path, events=("start",)):
        if _local(el.tag) != expected:
            raise UnknownFormat("%s: root element %s, expected %s" % (path, _local(el.tag), expected))
        return


def _one_date(s):
    """One date: (year, exact or "")."""
    s = s.strip()
    m = re.fullmatch(r"(\d{4})-(\d{2})-(\d{2})", s)
    if m:
        return int(m[1]), s
    m = re.fullmatch(r"(\d{1,2}|dd)/(\d{1,2}|mm)/(\d{4})", s)  # UK dd/mm/yyyy
    if m:
        y = int(m[3])
        if m[1].isdigit() and m[2].isdigit():
            return y, "%04d-%02d-%02d" % (y, int(m[2]), int(m[1]))
        return y, ""
    m = re.fullmatch(r"(\d{1,2}) ([a-z]{3})[a-z]* (\d{4})", s)  # OFAC 01 Jan 1960
    if m and m[2] in MONTHS:
        y = int(m[3])
        return y, "%04d-%02d-%02d" % (y, MONTHS[m[2]], int(m[1]))
    m = re.fullmatch(r"(?:[a-z]{3} )?(\d{4})", s)  # 1960, Jan 1960
    if m:
        return int(m[1]), ""
    return None


def parse_dob(s):
    """Free-text date of birth -> (year_from, year_to, exact) or None."""
    s = (s or "").strip().lower()
    if not s:
        return None
    approx = "circa" in s or "approx" in s
    if re.fullmatch(r"(?:(?:\d{1,2}|dd)/(?:\d{1,2}|mm)/)?\d{2}yy", s):
        return None  # UK "15/08/19yy": a century is no date (review 3, I1)
    s = re.sub(r"\b(circa|approximately|approx\.?|about)\b", "", s).strip()
    parts = [p.strip() for p in re.split(r"\s+to\s+|\s*-\s*(?=\d{4}$)", s) if p.strip()]
    if len(parts) == 2:
        a, b = _one_date(parts[0]), _one_date(parts[1])
        if a and b:
            return (min(a[0], b[0]) - (APPROX if approx else 0), max(a[0], b[0]) + (APPROX if approx else 0), "")
    d = _one_date(s)
    if d:
        if approx:
            return (d[0] - APPROX, d[0] + APPROX, "")
        return (d[0], d[0], d[1])
    m = re.search(r"(\d{4})", s)
    if m:
        y = int(m[1])
        return (y - APPROX, y + APPROX, "") if approx else (y, y, "")
    return None


# ---- UN Security Council Consolidated List ----

def un_note_dob(note, listed_year=""):
    """A date of birth the UN gives only in a note: a Gregorian year (with a
    month or not), or an age range "30-35 years old" counted back from the
    listing year. Hijri years (below 1700) are left to the Gregorian dates."""
    n = (note or "").lower()
    m = re.search(r"(\d{2})\s*-\s*(\d{2})\s*years?\s*old", n)
    if m and listed_year.isdigit():
        y = int(listed_year)
        return (y - int(m[2]) - 1, y - int(m[1]), "")
    years = [int(y) for y in re.findall(r"\b(1[7-9]\d{2}|20\d{2})\b", n)]
    if years:
        return (min(years), max(years), "")
    return None

def parse_un(path):
    _root_is(path, "CONSOLIDATED_LIST")
    root = ET.parse(path).getroot()
    published = (root.get("dateGenerated") or "")[:10]
    out = []
    for section, kind in (("INDIVIDUALS", "person"), ("ENTITIES", "entity")):
        for sec in _children(root, section):
            for el in sec:
                e = Entry("UN", _text(el, "REFERENCE_NUMBER") or _text(el, "DATAID"), kind)
                parts = [_text(el, t) for t in ("FIRST_NAME", "SECOND_NAME", "THIRD_NAME", "FOURTH_NAME")]
                e.add_name(" ".join(p for p in parts if p))
                for a in _children(el, "INDIVIDUAL_ALIAS") + _children(el, "ENTITY_ALIAS"):
                    e.add_name(_text(a, "ALIAS_NAME"))
                listed = _text(el, "LISTED_ON")[:4]
                for d in _children(el, "INDIVIDUAL_DATE_OF_BIRTH"):
                    typ = _text(d, "TYPE_OF_DATE").upper()
                    note = _text(d, "NOTE")
                    if _text(d, "FROM_YEAR"):
                        r = (int(_text(d, "FROM_YEAR")), int(_text(d, "TO_YEAR") or _text(d, "FROM_YEAR")), "")
                    elif _text(d, "DATE"):
                        r = parse_dob(_text(d, "DATE")[:10])
                    elif _text(d, "YEAR"):
                        r = parse_dob(_text(d, "YEAR"))
                    else:
                        r = un_note_dob(note, listed)  # a date given only in the note (review 2, m5)
                    if r and (typ == "APPROXIMATELY" or "approx" in note.lower()):
                        r = (r[0] - APPROX, r[1] + APPROX, "")
                    if r:
                        e.dobs.append(r)
                for n in _children(el, "NATIONALITY"):
                    for v in _children(n, "VALUE"):
                        e.add_nationality(v.text)
                if kind == "entity":
                    for a in _children(el, "ENTITY_ADDRESS"):
                        e.add_country(_text(a, "COUNTRY"))
                if e.names:
                    out.append(e)
    return published, out


# ---- OFAC SDN and Consolidated (classic XML) ----

OFAC_ENTITY = {"entity", "vessel", "aircraft"}


def parse_ofac(path, code):
    _root_is(path, "sdnList")
    out = []
    published = ""
    for _, el in ET.iterparse(path):
        tag = _local(el.tag)
        if tag == "Publish_Date":
            m = re.fullmatch(r"(\d{2})/(\d{2})/(\d{4})", (el.text or "").strip())
            if m:
                published = "%s-%s-%s" % (m[3], m[1], m[2])
        elif tag == "sdnEntry":
            t = _text(el, "sdnType").lower()
            e = Entry(code, _text(el, "uid"), "person" if t == "individual" else ("entity" if t in OFAC_ENTITY else "unknown"))
            e.add_name(" ".join(p for p in (_text(el, "firstName"), _text(el, "lastName")) if p))
            for al in _children(el, "akaList"):
                for a in al:
                    e.add_name(" ".join(p for p in (_text(a, "firstName"), _text(a, "lastName")) if p))
            for dl in _children(el, "dateOfBirthList"):
                for d in dl:
                    r = parse_dob(_text(d, "dateOfBirth"))
                    if r:
                        e.dobs.append(r)
            for listname in ("nationalityList", "citizenshipList"):
                for nl in _children(el, listname):
                    for n in nl:
                        e.add_nationality(_text(n, "country"))
            if e.kind == "entity":
                for al in _children(el, "addressList"):
                    for a in al:
                        e.add_country(_text(a, "country"))
            for il in _children(el, "idList"):
                for i in il:
                    it = _text(i, "idType")
                    if it.startswith("Digital Currency Address"):
                        e.addresses.append((it.rsplit("-", 1)[-1].strip(), _text(i, "idNumber")))
                    elif it == "Nationality of Registration" and _text(i, "idCountry"):
                        e.add_nationality(_text(i, "idCountry"))
                        if e.kind == "entity":
                            e.add_country(_text(i, "idCountry"))
            if e.names:
                out.append(e)
            el.clear()
    return published, out


# ---- EU Financial Sanctions Files ----

def parse_eu(path):
    _root_is(path, "export")
    out = []
    published = ""
    for ev, el in ET.iterparse(path, events=("start", "end")):
        tag = _local(el.tag)
        if ev == "start":
            if tag == "export" and not published:
                published = (el.get("generationDate") or "")[:10]
            continue
        if tag != "sanctionEntity":
            continue
        kind = "unknown"
        for c in el:
            if _local(c.tag) == "subjectType":
                kind = {"person": "person", "enterprise": "entity"}.get(c.get("code"), "unknown")
        e = Entry("EU-FSF", el.get("euReferenceNumber") or el.get("logicalId") or "", kind)
        for c in el:
            ct = _local(c.tag)
            if ct == "nameAlias":
                e.add_name(c.get("wholeName") or " ".join(
                    p for p in (c.get("firstName"), c.get("middleName"), c.get("lastName")) if p))
            elif ct == "birthdate":
                circa = (c.get("circa") or "").lower() == "true"
                w = APPROX if circa else 0
                if c.get("yearRangeFrom") or c.get("yearRangeTo"):
                    # a lone yearRangeTo is read too (review 2, m5)
                    yf = int(c.get("yearRangeFrom") or c.get("yearRangeTo"))
                    yt = int(c.get("yearRangeTo") or yf)
                    e.dobs.append((yf - w, yt + w, ""))
                else:
                    r = parse_dob(c.get("birthdate") or "") or parse_dob(c.get("year") or "")
                    if r:
                        e.dobs.append((r[0] - w, r[1] + w, "") if circa else r)
            elif ct == "citizenship":
                e.add_nationality(c.get("countryDescription"), c.get("countryIso2Code"))
            elif ct == "address" and kind == "entity":
                e.add_country(c.get("countryDescription"), c.get("countryIso2Code"))
        if e.names:
            out.append(e)
        el.clear()
    return published, out


# ---- UK Sanctions List (FCDO) ----

def parse_uk(path):
    _root_is(path, "Designations")
    out = []
    published = ""
    for _, el in ET.iterparse(path):
        tag = _local(el.tag)
        if tag == "DateGenerated":
            m = re.fullmatch(r"(\d{2})/(\d{2})/(\d{4})", (el.text or "").strip())
            if m:
                published = "%s-%s-%s" % (m[3], m[2], m[1])
        elif tag == "Designation":
            ie = _text(el, "IndividualEntityShip").lower()
            e = Entry("UK-SL", _text(el, "UniqueID"),
                      "person" if ie == "individual" else ("entity" if ie in ("entity", "ship") else "unknown"))
            for ns in _children(el, "Names"):
                for n in ns:
                    parts = [_text(n, "Name%d" % i) for i in range(1, 7)]
                    e.add_name(" ".join(p for p in parts if p))
            for d in el.iter():
                dt = _local(d.tag)
                if dt == "DOB":
                    r = parse_dob(d.text)
                    if r:
                        e.dobs.append(r)
                elif dt == "Nationality":
                    e.add_nationality(d.text)
                elif dt == "AddressCountry" and e.kind == "entity":
                    e.add_country(d.text)
            if e.names:
                out.append(e)
            el.clear()
    return published, out


# ---- UAE Local Terrorist List (PDF, Arabic with Latin-script names) ----

def _uae_rows(lines):
    """The row of each line: (table, serial). The PDF prints each row's serial
    number on a line of its own; the numbers run 1, 2, 3... and start again
    at 1 for each table (review 2, m9). Lines before the first row get None."""
    rows, cur, prev, table = [], None, 0, 0
    for i, line in enumerate(lines):
        t = line.strip()
        # "(1)" in a decision reference is printed over three lines: not a serial.
        bracketed = (i > 0 and lines[i - 1].strip() == "(") or (i + 1 < len(lines) and lines[i + 1].strip() == ")")
        if re.fullmatch(r"\d{1,3}", t) and not bracketed:
            n = int(t)
            if n == prev + 1 and table:
                cur, prev = (table, n), n
            elif n == 1:
                table += 1
                cur, prev = (table, 1), 1
        rows.append(cur)
    return rows


def _latin_chunks(line):
    return [c.strip() for c in re.findall(r"[A-Za-z][A-Za-z '\.\-]{2,}", line)]


def uae_entries(raw_text):
    """The Latin-script names in the PDF's text. When the text carries the
    printed rows (serial numbers on lines of their own), one entry per row,
    referenced as "table T, row N", with its names, its family-name cell and
    its dates of birth (printed month/day/year); otherwise one entry per full
    name, as in v2. The family-name cell (which repeats the end of the full
    name) is kept as the entry's `family`, so that a given name plus family
    name can be matched."""
    lines = raw_text.splitlines()
    rows = _uae_rows(lines)
    if any(rows):
        return _uae_by_row(lines, rows)
    pieces = []
    seen = set()
    for line in lines:
        for chunk in _latin_chunks(line):
            key = re.sub(r"[^A-Za-z]", "", chunk).upper()
            if len(key) < 6 or key in seen:
                continue
            seen.add(key)
            pieces.append((chunk, key))
    keys = [k for _, k in pieces]
    out = []
    for chunk, key in pieces:
        if any(o != key and len(o) > len(key) and o.endswith(key) for o in keys):
            continue  # a family-name cell
        e = Entry("AE-LTL", "", "unknown")
        e.add_name(chunk)
        fam = [k for k in keys if k != key and len(k) < len(key) and key.endswith(k)]
        e.family = max(fam, key=len) if fam else ""
        out.append(e)
    for i, e in enumerate(out):
        e.ref = "name %d (search the PDF for it)" % (i + 1)
    return out


# The category cell of a UAE row, in Arabic: a terrorist person, or a
# terrorist entity or organisation (review 3, m5). The PDF text may use
# Arabic presentation forms; NFKC folds them to the plain letters.
UAE_PERSON = "شخص"
UAE_ENTITY = ("كيان", "تنظيم")


def _uae_kind(line):
    t = unicodedata.normalize("NFKC", line)
    if UAE_PERSON in t:
        return "person"
    if any(w in t for w in UAE_ENTITY):
        return "entity"
    return ""


def _uae_by_row(lines, rows):
    by_row = {}
    order = []
    prev_latin = False
    for line, row in zip(lines, rows):
        if row is None:
            continue
        if row not in by_row:
            by_row[row] = {"chunks": [], "dates": [], "kind": "", "nat": None}
            order.append(row)
            prev_latin = False
        r = by_row[row]
        t = line.strip()
        if r["kind"] and r["nat"] is None:
            # The nationality cell is printed on the line right after the
            # category cell (agent review 4, m1); "-" or another text gives none.
            r["nat"] = countries.arabic_code(t)
        if not r["kind"]:
            r["kind"] = _uae_kind(t)
        m = re.fullmatch(r"(\d{1,2})/(\d{1,2})/(\d{4})", t)
        if m and not prev_latin:
            continue  # a date that does not follow the name cells is not a birth date
        if m:
            a, b = int(m[1]), int(m[2])
            # Printed month/day/year in most rows (7/13/1989), but not in all:
            # the exact date is kept only when the order is certain; otherwise
            # the year alone.
            if 1 <= a <= 12 < b <= 31:
                r["dates"].append("%s-%02d-%02d" % (m[3], a, b))
            elif 1 <= b <= 12 < a <= 31:
                r["dates"].append("%s-%02d-%02d" % (m[3], b, a))
            elif 1 <= a <= 12 and 1 <= b <= 12:
                r["dates"].append(m[3])
            prev_latin = False
            continue
        prev_latin = bool(_latin_chunks(line)) and len(re.sub(r"[^A-Za-z]", "", t)) >= 6
        for chunk in _latin_chunks(line):
            key = re.sub(r"[^A-Za-z]", "", chunk).upper()
            if len(key) >= 3 and key not in [k for _, k in r["chunks"]]:
                r["chunks"].append((chunk, key))
    out = []
    for row in order:
        r = by_row[row]
        keys = [k for _, k in r["chunks"]]
        names, fams = [], []
        for chunk, key in r["chunks"]:
            if any(o != key and len(o) > len(key) and o.endswith(key) for o in keys):
                fams.append(key)  # the family-name cell of this row
            elif len(key) >= 6:
                names.append(chunk)
        if not names:
            continue
        e = Entry("AE-LTL", "table %d, row %d" % row, r["kind"] or "unknown")
        for n in names:
            e.add_name(n)
        e.family = max(fams, key=len) if fams else ""
        if r["nat"]:
            if e.kind == "entity":
                e.add_country("", r["nat"])
            else:
                e.add_nationality(countries.FIRST.get(r["nat"], r["nat"]), r["nat"])
        if r["dates"] and e.kind != "entity":
            # The date of birth is the row's first date; later ones are the
            # identity document's issue and expiry dates.
            d = r["dates"][0]
            e.dobs.append((int(d[:4]), int(d[:4]), d if len(d) == 10 else ""))
        out.append(e)
    return out


def parse_uae_pdf(path):
    """Needs pdftotext and pdfinfo (poppler-utils). The PDF is a printed
    spreadsheet: Latin-script names come out without spaces, so they are
    matched on letters (an organisation's name can keep broken spacing, which
    the letters route ignores). Each row's serial number and table, and its
    printed dates of birth, are read from the rows."""
    with open(path, "rb") as f:
        if f.read(5) != b"%PDF-":
            raise UnknownFormat(path + ": not a PDF")
    info = subprocess.run(["pdfinfo", path], capture_output=True, text=True, check=True).stdout
    published = ""
    m = re.search(r"CreationDate:\s+\w{3} (\w{3})\s+(\d{1,2}) [\d:]+ (\d{4})", info)
    if m and m[1].lower() in MONTHS:
        published = "%s-%02d-%02d" % (m[3], MONTHS[m[1].lower()], int(m[2]))
    raw = subprocess.run(["pdftotext", "-raw", path, "-"], capture_output=True, text=True, check=True).stdout
    return published, uae_entries(raw)


def parse(code, parser, path):
    if parser == "un":
        return parse_un(path)
    if parser == "ofac":
        return parse_ofac(path, code)
    if parser == "eu":
        return parse_eu(path)
    if parser == "uk":
        return parse_uk(path)
    if parser == "uae_pdf":
        return parse_uae_pdf(path)
    raise ValueError("unknown parser " + parser)
