"""Name matching against the parsed lists. Standard library only.

Method (benchmark: the UAE Central Bank's May 2026 review used Levenshtein
similarity of 90% for the UAE list and 95% for the UN list; our referral
threshold is lower so that more cases reach the officer):
  - names are normalised: accents removed, case folded, punctuation dropped,
    titles and the article al/el/ul removed, common transliterations folded to
    one form (Mohammed/Muhammad/Mohamad, Ahmed/Ahmad, Hasan/Hassan, ...);
  - four routes, the highest score kept:
      1. the whole name, words in any order (Levenshtein);
      2. the whole name, letters only (spacing and hyphens do not matter);
      3. word by word, with the best pairing, for a shorter form, an initial
         or the same number of words: each word must reach 75% (or sound alike
         once vowels and doubled letters are ignored), and the length-weighted
         average must reach the referral threshold; a 3% penalty applies to a
         shorter form, and a name with an initial scores at most 90%;
      4. the UAE list prints names without spaces: a given name and family
         name found in order in the printed name scores 88% (86% with another
         spelling or one letter changed);
  - a candidate scores at least REFER (85%);
  - a strong match needs the whole name (the best of routes 1 and 2, kept on
    every candidate whatever route scored highest) at STRONG (92%) or more,
    a nationality that does not differ, and either the exact full date of
    birth (neither side 1 January), or a year that agrees together with the
    nationality, or no date on the list together with the nationality. A
    1 January date is a year only; a listed range of more than 10 years, a
    near date (the same year, day and month swapped) or no date given is
    never strong, only high priority. A declared source wallet that is a
    listed address is strong.
  - input the agent cannot read or that is incomplete (no Latin letters, a
    missing or unknown kind, a person without a date of birth or nationality,
    a malformed, early or future date, addresses not given as a list) is
    referred to the officer, never found eligible. A subject without a kind
    is screened against persons and entities.
The agent only recommends. The compliance officer decides every case.
"""
import re
import unicodedata

from . import countries

REFER = 0.85
STRONG = 0.92
SUBSET_PENALTY = 0.97
WORD_FLOOR = 0.75
INITIAL_SCORE = 0.85
INITIAL_CAP = 0.90
SOUND_ALIKE = 0.90
UAE_FAMILY_SCORE = 0.88
UAE_NEAR_SCORE = 0.86

TITLES = {"mr", "mrs", "ms", "miss", "dr", "haji", "hajji", "mullah", "sheikh", "shaikh",
          "sir", "lord", "prof", "general", "gen", "col", "maulawi", "maulavi", "qari", "mufti"}
ARTICLES = {"al", "el", "ul"}
FOLD = str.maketrans({"ß": "ss", "ø": "o", "Ø": "o", "æ": "ae", "Æ": "ae", "đ": "d", "Đ": "d",
                      "ł": "l", "Ł": "l", "ı": "i", "œ": "oe", "Œ": "oe", "þ": "th", "Þ": "th",
                      "ð": "d", "Ð": "d", "ħ": "h", "Ħ": "h", "ə": "a", "Ə": "a", "ŋ": "ng", "Ŋ": "ng",
                      # typographic dashes and quotes (review 2, m2)
                      "\u2010": "-", "\u2011": "-", "\u2012": "-", "\u2013": "-", "\u2014": "-",
                      "\u2015": "-", "\u2212": "-", "\u2018": "'", "\u2019": "'", "\u02bb": "'",
                      "\u02bc": "'", "\u201c": '"', "\u201d": '"', "\u00b4": "'",
                      # Latin letters of West African, Sami and other alphabets (review 3, m1)
                      "ɔ": "o", "Ɔ": "o", "ɛ": "e", "Ɛ": "e", "ɓ": "b", "Ɓ": "b", "ɗ": "d", "Ɗ": "d",
                      "ƙ": "k", "Ƙ": "k", "ƴ": "y", "Ƴ": "y", "ŧ": "t", "Ŧ": "t", "ĸ": "k", "ª": "a", "º": "o",
                      # a soft hyphen and zero-width characters are dropped
                      "\u00ad": "", "\u200b": "", "\u200c": "", "\u200d": "", "\ufeff": ""})

# Joined forms written as one word on many passports (review 2, I5):
# "Abdulrahman" is compared as "abd rahman". Longest prefix first.
JOINED = ("abdoul", "abdul", "abdel", "abdal", "abdol", "abdu", "abd", "abou", "abu")

_FAMILIES = {
    "muhammad": "mohammed mohammad mohamed mohamad muhammed muhamad mohammod mohamud muhammet mehmet mohd mhd",
    "ahmad": "ahmed ahmet",
    "hasan": "hassan hasen",
    "husain": "hussein hussain husayn hussien husein hosein hossein",
    "yusuf": "youssef yousef yousuf yusef youssouf yousif yusif",
    "umar": "omar omer",
    "usama": "osama usamah osamah",
    "abd": "abdul abdel abdal abdoul abdu abdol",
    "abdullah": "abdallah abdulla abdellah",
    "ibrahim": "ebrahim ibraheem brahim",
    "ismail": "ismael esmail",
    "mustafa": "mostafa moustafa mustapha",
    "mahmud": "mahmoud mehmood mahmood",
    "khalid": "khaled",
    "said": "saeed sayed saeid sayyid sayid",
    "hamid": "hameed",
    "rashid": "rasheed",
    "zaid": "zayd zeid",
    "salih": "saleh",
    "jamal": "gamal",
    "abu": "abou",
    "bin": "ben ibn",
    "yahya": "yehia yahia",
    "isa": "issa eesa",
    "musa": "moussa mousa",
    "sulaiman": "suleiman sulayman soliman suleyman",
    "uthman": "othman osman usman",
    "aziz": "azeez",
    "karim": "kareem",
    "nasir": "nasser naser nassir",
}
TRANSLIT = {v: k for k, vs in _FAMILIES.items() for v in vs.split()}


def tokens(name):
    """Normalised words of a name, Latin letters and digits only."""
    s = unicodedata.normalize("NFKD", (name or "").translate(FOLD))
    s = "".join(c for c in s if not unicodedata.combining(c)).lower()
    s = re.sub(r"['`’ʼ]", "", s)
    s = re.sub(r"[^a-z0-9]+", " ", s)
    return [t for t in s.split() if t not in TITLES]


def split_joined(t):
    """A joined compound split before comparing: abdulrahman -> abd rahman.
    A word that is itself a known name (abdullah, abubakr's own families) stays."""
    if t in TRANSLIT or t in _FAMILIES:
        return [t]
    for p in JOINED:
        rest = t[len(p):]
        if t.startswith(p) and len(rest) >= 3 and rest not in ARTICLES:
            if rest.startswith(("al", "ul", "el")) and len(rest) >= 6:
                rest = rest[2:]  # abdulalrahman, abdelelah
            return [fold(p), rest]
    return [t]


def fold(t):
    return TRANSLIT.get(t, t)


def skeleton(t):
    """Consonants in order, doubled letters and vowel runs reduced: names that
    sound alike (Hasan/Hassan, Hussein/Husain) share a skeleton."""
    t = re.sub(r"(.)\1+", r"\1", t)
    t = re.sub(r"[aeiouy]+", "a", t)
    return t


def ratio(a, b, floor=0.0):
    """Levenshtein similarity 1 - distance/max(len). Returns 0.0 early when
    the result cannot reach floor."""
    if a == b:
        return 1.0
    la, lb = len(a), len(b)
    m = max(la, lb)
    if m == 0:
        return 1.0
    maxd = int((1.0 - floor) * m + 1e-9)
    if abs(la - lb) > maxd:
        return 0.0
    if la > lb:
        a, b, la, lb = b, a, lb, la
    prev = list(range(lb + 1))
    for i in range(1, la + 1):
        cur = [i] + [0] * lb
        ca = a[i - 1]
        best = i
        for j in range(1, lb + 1):
            v = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (ca != b[j - 1]))
            cur[j] = v
            if v < best:
                best = v
        if best > maxd:
            return 0.0
        prev = cur
    d = prev[lb]
    return 1.0 - d / m if d <= maxd else 0.0


class Name:
    __slots__ = ("raw", "toks", "words", "sorted", "letters", "skels", "unsplit")

    def __init__(self, raw):
        self.raw = raw
        self.toks = tokens(raw)
        # words for comparison: articles dropped, transliterations folded
        parts = [w for t in self.toks for w in split_joined(t)]
        self.words = [fold(t) for t in parts if t not in ARTICLES] or [fold(t) for t in parts]
        self.unsplit = None
        if len(parts) != len(self.toks):
            u = object.__new__(Name)
            u.raw, u.toks, u.unsplit = raw, self.toks, None
            u.words = [fold(t) for t in self.toks if t not in ARTICLES] or [fold(t) for t in self.toks]
            u.sorted = " ".join(sorted(u.words))
            u.letters = "".join(self.toks)
            u.skels = [skeleton(w) for w in u.words]
            self.unsplit = u
        self.sorted = " ".join(sorted(self.words))
        self.letters = "".join(self.toks)
        self.skels = [skeleton(w) for w in self.words]


def word_score(a, sa, b, sb):
    if a == b:
        return 1.0
    if len(a) == 1:  # an initial
        return INITIAL_SCORE if b.startswith(a) else 0.0
    if len(b) == 1:
        return INITIAL_SCORE if a.startswith(b) else 0.0
    r = ratio(a, b, WORD_FLOOR)
    # Sound-alike, but never across two different known name families
    # (hasan and husain share a skeleton; review 2, I4).
    if sa == sb and len(sa) >= 3 and not (a in _FAMILIES and b in _FAMILIES):
        r = max(r, SOUND_ALIKE)
    return r


def _words_route(short, long_):
    """Each word of `short` matched to a distinct word of `long_`."""
    sw, ss, lw, ls = short.words, short.skels, long_.words, long_.skels
    if len(sw) < 2 or len(lw) < len(sw):
        return 0.0
    # An initial on either side caps the score (review 2: the longer name
    # tried as the short one escaped the cap).
    initials = sum(1 for w in sw if len(w) == 1) + sum(1 for w in lw if len(w) == 1)
    # Names with the same number of words are compared word by word too, with
    # the best pairing (review 2, I5: one vowel changed in each word, or the
    # order reversed and a first letter changed, escaped the sorted string).
    full_words = [w for w in sw if len(w) > 1]
    if len(full_words) < 2 and not any(len(w) >= 4 for w in full_words):
        return 0.0  # an initial needs a word of 4 letters or more beside it
    used = set()
    total = weight = 0.0
    for w, s in zip(sw, ss):
        best, bj = 0.0, -1
        for j, (u, us) in enumerate(zip(lw, ls)):
            if j in used:
                continue
            r = word_score(w, s, u, us)
            if r > best:
                best, bj = r, j
        floor = INITIAL_SCORE if len(w) == 1 else WORD_FLOOR
        if best < floor:
            return 0.0
        used.add(bj)
        wt = max(len(w), 1)
        total += best * wt
        weight += wt
    score = total / weight
    if len(lw) > len(sw):
        score *= SUBSET_PENALTY
    if initials:
        score = min(score, INITIAL_CAP)
    return score


def _spellings(w):
    """A word and its other spellings in the same transliteration family."""
    c = fold(w)
    out = {w, c}
    if c in _FAMILIES:
        out.update(_FAMILIES[c].split())
    return out


def _near(a, b):
    """One edit at most, or the same skeleton (a doubled letter, a vowel)."""
    return a == b or (len(a) >= 4 and ratio(a, b, 0.0) >= 1.0 - 1.0 / max(len(a), len(b)) - 1e-9) or skeleton(a) == skeleton(b)


def _find_near(word, letters, end):
    """Start of a spelling of `word`, within one edit, that ends at or before
    `end` in `letters`; -1 when none."""
    for g in _spellings(word):
        i = letters.find(g)
        if 0 <= i and i + len(g) <= end:
            return i
    if len(word) < 4:
        return -1
    for L in (len(word) - 1, len(word), len(word) + 1):
        for i in range(0, end - L + 1):
            if _near(word, letters[i:i + L]):
                return i
    return -1


def _uae_route(inv, entry, cand):
    """Given name and family name, in that order, in a UAE printed name (the
    investor's two names are tried both ways round). Spelling variants of the
    same family count, and one edit in each name (review 2, I5); an inexact
    find scores UAE_NEAR_SCORE."""
    if entry.list != "AE-LTL" or len(inv.toks) < 2:
        return 0.0
    letters = cand.letters
    for given, family in ((inv.toks[0], inv.toks[-1]), (inv.toks[-1], inv.toks[0])):
        if len(given) < 3 or len(family) < 3:
            continue
        fam_exact = (entry.family and entry.family.lower() == family) or letters.endswith(family)
        fam_near = fam_exact or any(
            (entry.family and _near(f, entry.family.lower())) or
            any(_near(f, letters[len(letters) - L:]) for L in (len(f) - 1, len(f), len(f) + 1) if 0 < L < len(letters))
            for f in _spellings(family))
        if not fam_near:
            continue
        end = len(letters) - max(len(family) - 1, 1)
        for g in _spellings(given):
            i = letters.find(g)
            if 0 <= i and i + len(g) <= end:
                return UAE_FAMILY_SCORE if fam_exact and g == given else UAE_NEAR_SCORE
        if _find_near(given, letters, end) >= 0:
            return UAE_NEAR_SCORE
    return 0.0


ROUTES = ("whole name, word order ignored", "whole name, letters only",
          "word by word", "given and family name in the printed UAE name")
WHOLE = ROUTES[:2]


def whole_score(inv, cand):
    """The whole name's score (routes 1 and 2): the only score that can make
    a candidate strong (review 3, I2)."""
    return max(ratio(inv.sorted, cand.sorted, REFER), ratio(inv.letters, cand.letters, REFER))


def score(inv, cand, entry=None):
    s1 = ratio(inv.sorted, cand.sorted, REFER)
    s2 = ratio(inv.letters, cand.letters, REFER)
    s3 = max(_words_route(inv, cand), _words_route(cand, inv))
    if inv.unsplit is not None or cand.unsplit is not None:
        # The joined-compound split can lose a shorter form: the unsplit words
        # are tried too (review 3, m6).
        iu, cu = inv.unsplit or inv, cand.unsplit or cand
        s3 = max(s3, _words_route(iu, cu), _words_route(cu, iu))
    s4 = _uae_route(inv, entry, cand) if entry is not None else 0.0
    scores = (s1, s2, s3, s4)
    best = max(scores)
    return best, ROUTES[scores.index(best)]


DOB_NEAR = ("same year", "day and month swapped")
DOB_SHOWN = ("exact", "match", "wide range") + DOB_NEAR
WIDE_YEARS = 10  # a listed window wider than this is no date for the strong rule


def dob_check(inv_dob, entry):
    """How the investor's date of birth compares with the listed ones:
      exact                 the same full date, neither of them 1 January;
      match                 a listed year, an approximate year or a range of at
                            most 10 years holds the investor's year; a
                            1 January date, listed or declared, counts as a
                            year only (a common placeholder);
      wide range            only a listed range of more than 10 years holds it;
      day and month swapped the listed full date with day and month swapped;
      same year             a listed full date in the same year, another day;
      differs               no listed date or range holds the investor's year;
      none listed           the list gives no date of birth;
      not given             the investor gave none.
    (review 2, I2 and I3; review 3, I1)."""
    if not inv_dob:
        return "not given"
    if not entry.dobs:
        return "none listed"
    y = int(inv_dob[:4])
    inv_jan1 = inv_dob[5:] == "01-01"
    rank = {"match": 5, "wide range": 4, "day and month swapped": 3, "same year": 2, "differs": 1}
    found = "differs"
    for yf, yt, exact in entry.dobs:
        r = "differs"
        if exact and exact[5:] != "01-01":
            if exact == inv_dob and not inv_jan1:
                return "exact"
            if exact[:4] == inv_dob[:4]:
                if inv_jan1:
                    r = "match"  # the investor's date is a year only
                elif exact[5:7] == inv_dob[8:10] and exact[8:10] == inv_dob[5:7]:
                    r = "day and month swapped"
                else:
                    r = "same year"
        elif yf <= y <= yt:
            r = "match" if yt - yf + 1 <= WIDE_YEARS else "wide range"
        if rank[r] > rank[found]:
            found = r
    return found


def nat_check(inv_code, entry):
    """The nationality, or for an entity the country (of registration, given
    by the investor) against the entry's nationalities, or for a listed
    entity its listed countries too: addresses and registrations (agent
    review 4, I1)."""
    codes = entry.nat_codes
    if entry.kind == "entity":
        codes = codes | entry.countries
    if not inv_code or not codes:
        return "unknown"
    return "match" if inv_code in codes else "differs"


KINDS = {"person": "person", "individual": "person", "natural person": "person",
         "entity": "entity", "company": "entity", "organisation": "entity", "organization": "entity",
         "legal person": "entity", "enterprise": "entity"}

_PUNCT_OK = set(" '.,()-/")


SCRIPT_PROBLEM = "part of the name is in a script the lists are not searched in"
FOLD_PROBLEM = "the name has a Latin letter the agent cannot fold to a-z"


def _script_problem(name):
    """The problem with a name's characters, or "": a letter that is not
    Latin script (decided by its Unicode name, review 2, m2), a Latin letter
    that does not fold to a-z (review 3, m1), or a character that is neither
    a letter, a mark, a digit, punctuation nor a symbol."""
    for ch in unicodedata.normalize("NFC", name.translate(FOLD)):
        if ch in _PUNCT_OK or ch.isspace():
            continue
        cat = unicodedata.category(ch)
        if cat.startswith("L"):
            if not unicodedata.name(ch, "").startswith("LATIN"):
                return SCRIPT_PROBLEM
            # A Latin letter must fold to a-z, or tokens() would drop it.
            t = "".join(c for c in unicodedata.normalize("NFKD", ch.translate(FOLD)) if not unicodedata.combining(c)).lower()
            if not re.fullmatch("[a-z]+", t):
                return FOLD_PROBLEM
        elif cat.startswith(("M", "P", "S")) or cat == "Nd":
            continue  # marks, punctuation and symbols are dropped by tokens()
        else:
            return SCRIPT_PROBLEM
    return ""


def _real_past_date(d):
    import datetime
    try:
        v = datetime.date(int(d[:4]), int(d[5:7]), int(d[8:10]))
    except ValueError:
        return False
    return v <= datetime.date.today()


def validate(person):
    """Problems that stop a reliable screening. Any problem means the subject
    is referred to the officer, never found eligible."""
    problems = []
    name = person.get("name", "")
    if not isinstance(name, str):
        problems.append("the name is not text")
        name = ""
    toks = tokens(name)
    if not name.strip():
        problems.append("no name given")
    elif not any(len(t) >= 2 and re.search("[a-z]", t) for t in toks):
        problems.append("the name has no Latin-script word the lists can be searched with")
    elif _script_problem(name):
        problems.append(_script_problem(name))
    kind = person.get("kind")
    if kind is None or (isinstance(kind, str) and not kind.strip()):
        problems.append("no kind given (person or entity): screened against both")
    elif not isinstance(kind, str) or kind.strip().lower() not in KINDS:
        problems.append("unknown kind %r (use person or entity)" % (kind,))
    is_person = isinstance(kind, str) and KINDS.get(kind.strip().lower()) == "person"
    dob = person.get("dob")
    if dob:
        if isinstance(dob, str) and re.fullmatch(r"1[0-8]\d{2}-\d{2}-\d{2}", dob):
            problems.append("date of birth %r is before 1900" % dob)
        elif not isinstance(dob, str) or not re.fullmatch(r"(19|20)\d{2}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])", dob):
            problems.append("date of birth %r is not YYYY-MM-DD" % (dob,))
        elif not _real_past_date(dob):
            problems.append("date of birth %r is not a real past date" % dob)
    elif is_person:
        problems.append("no date of birth given for a person")
    nat = person.get("nationality", "")
    if not isinstance(nat, str):
        problems.append("the nationality is not text")
    elif countries.not_given(nat):
        if is_person:
            problems.append("no nationality given for a person")
    elif not countries.code(nat):
        problems.append("nationality %r is not recognised (use the country name or ISO code)" % nat)
    addrs = person.get("source_addresses", [])
    if not isinstance(addrs, list) or not all(isinstance(a, str) for a in addrs):
        problems.append("source_addresses must be a list of addresses")
    return problems


def bp(x):
    return int(round(x * 10000))


class Index:
    """All names of all loaded lists, ready for screening."""

    def __init__(self, entries):
        self.items = []  # (Name, entry)
        self.addresses = {}
        for e in entries:
            for n in e.names:
                nm = Name(n)
                if nm.letters:
                    self.items.append((nm, e))
            for cur, addr in e.addresses:
                self.addresses.setdefault(addr.strip().lower(), []).append((cur, e))

    def screen(self, person):
        """person: dict with name, kind (person|entity), dob, nationality,
        source_addresses. Returns (recommendation, candidates, problems)."""
        problems = validate(person)
        name = person.get("name", "")
        inv = Name(name if isinstance(name, str) else "")
        k = person.get("kind")
        kind = KINDS.get(k.strip().lower(), "") if isinstance(k, str) else ""
        # No kind, or an unknown one: screened against persons and entities
        # (review 2, I1); the problem refers the subject in any case.
        kinds = (kind,) if kind else ("person", "entity")
        dob = person.get("dob") if person.get("dob") and not any("date of birth" in p for p in problems) else ""
        nat = person.get("nationality", "")
        inv_code = countries.code(nat) if isinstance(nat, str) else ""
        best, whole = {}, {}
        if inv.letters:
            for nm, e in self.items:
                if e.kind != "unknown" and e.kind not in kinds:
                    continue
                s, route = score(inv, nm, e)
                if s < REFER:
                    continue
                key = (e.list, e.ref)
                w = whole_score(inv, nm)
                if w > whole.get(key, 0.0):
                    whole[key] = w
                if key not in best or s > best[key][0]:
                    # An entity has no date of birth to compare (review 3, m7).
                    level = "none listed" if kind == "entity" else dob_check(dob, e)
                    best[key] = (s, {"list": e.list, "ref": e.ref, "kind": e.kind, "listed_name": nm.raw,
                                     "score_bp": bp(s), "route": route,
                                     "dob": level, "nationality": nat_check(inv_code, e)})
        cands = []
        for key, (_, c) in best.items():
            c["whole_bp"] = bp(whole.get(key, 0.0))
            cands.append(c)
        addrs = person.get("source_addresses", [])
        if isinstance(addrs, str):
            addrs = [addrs]  # still checked; the problem refers the subject
        for a in addrs if isinstance(addrs, list) else []:
            if not isinstance(a, str):
                continue
            for cur, e in self.addresses.get(a.strip().lower(), []):
                cands.append({"list": e.list, "ref": e.ref, "kind": e.kind,
                              "listed_name": e.names[0], "score_bp": 10000,
                              "route": "source of funds: listed %s address" % cur,
                              "dob": "n/a", "nationality": "n/a", "address": a, "whole_bp": 0})
        for c in cands:
            c["priority"] = priority(c)
            c["note"] = note(c)
        # Evidence first, then the score (review 2, I4).
        cands.sort(key=lambda c: (evidence_rank(c), -c["score_bp"], c["list"], c["ref"]))
        if any(is_strong(c) for c in cands):
            return "not eligible: restrict", cands, problems
        if cands or problems:
            return "refer to the officer", cands, problems
        return "eligible", cands, problems


def evidence_rank(c):
    """0 is the strongest evidence: a listed source wallet, then a strong
    match, an exact date, a year that agrees, a wide range, a near date, the
    nationality; a date that differs comes last."""
    if c["route"].startswith("source of funds"):
        return 0
    if is_strong(c):
        return 1
    order = {"exact": 2, "match": 3, "wide range": 4, "day and month swapped": 5, "same year": 5}
    if c["dob"] in order:
        return order[c["dob"]]
    if c["dob"] == "differs":
        return 8
    if c["nationality"] == "match":
        return 6
    return 7


def whole_bp(c):
    return c.get("whole_bp", c["score_bp"] if c["route"] in WHOLE else 0)


def is_strong(c):
    """Strong (recommend restrict), only: a listed source wallet; or the whole
    name at 92% or more, the nationality not differing, and either the exact
    full date of birth, or a year that agrees together with the nationality,
    or no date on the list together with the nationality (review 3, I1, I2).
    A listed range of more than 10 years that holds the year counts as no
    date, so it is strong only with the nationality too (agent review 4, m1);
    for an entity the nationality is its country, listed as a nationality,
    an address or a registration (agent review 4, I1). A near date, a date
    not given or a differing date is never strong."""
    if c["route"].startswith("source of funds"):
        return True
    if whole_bp(c) < bp(STRONG) or c["nationality"] == "differs":
        return False
    if c["dob"] == "exact":
        return True
    if c["dob"] in ("match", "none listed", "wide range"):
        return c["nationality"] == "match"
    return False


def priority(c):
    """high: strong, or close enough that the officer should look first."""
    if is_strong(c) or c["dob"] == "exact":
        return "high"
    if whole_bp(c) >= bp(STRONG) and c["dob"] in ("match", "wide range", "none listed", "not given") + DOB_NEAR:
        return "high"
    return "normal"


def note(c):
    if c["route"].startswith("source of funds"):
        return "The declared source wallet is listed."
    whole = whole_bp(c) >= bp(STRONG)
    if is_strong(c):
        if c["dob"] == "exact":
            return "Strong match: the whole name and the exact date of birth agree."
        if c["dob"] == "match":
            return "Strong match: the whole name, the year of birth and the nationality agree."
        if c["dob"] == "wide range":
            return "Strong match: the whole name and the nationality agree; the list gives only a range of more than 10 years, which holds the year of birth."
        if c.get("kind") == "entity":
            return "Strong match: the whole name and the country agree (a company has no date of birth)."
        return "Strong match: the whole name and the nationality agree; the list gives no date of birth."
    part = "the name agrees only in part (a shorter form, an initial or a printed form)"
    if whole_bp(c) >= bp(REFER):
        # A full name a little below the strong threshold (agent review 4, m2).
        part = "the whole name agrees only approximately (%.2f%%)" % (whole_bp(c) / 100)
    if c["dob"] == "exact":
        if whole:
            return "High priority: the whole name and the exact date of birth agree, but the nationality differs. The officer compares the documents."
        return "High priority: the exact date of birth agrees; %s." % part
    if not whole:
        if c["dob"] == "differs":
            return "No listed date or range holds the year of birth: probably another person; the officer may clear it."
        if c["dob"] in ("match", "wide range") + DOB_NEAR:
            return "The year of birth agrees (%s); %s. The officer decides." % (c["dob"], part)
        return "Name similarity only. The officer decides."
    if c["dob"] in DOB_NEAR:
        return "High priority: the whole name agrees and the year of birth is the same (%s); possibly a keying error. The officer compares the documents." % c["dob"]
    if c["dob"] == "match":
        return ("High priority: the whole name and the year of birth agree; the nationality differs or is not known. The officer compares the documents."
                if c["nationality"] != "match" else "High priority: the whole name and the year of birth agree. The officer compares the documents.")
    if c["dob"] == "wide range":
        return "High priority: the whole name agrees and the year of birth is inside a listed range of more than 10 years. The officer compares the documents."
    if c["dob"] == "not given":
        return "High priority: the whole name agrees; no date of birth was given to compare."
    if c["dob"] == "none listed":
        return "High priority: the whole name agrees; the list gives no date of birth and the nationality does not agree or is not known."
    return "The whole name agrees closely but no listed date or range holds the year of birth. The officer compares the documents before clearing."
