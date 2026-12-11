"""Tests for the screening agent v5. Synthetic fixtures only (no real list data).

  python3 -m unittest discover -s agent_v5/tests -v

With CB_REAL_LISTS=<folder made by `download`>, more tests run on the real
lists: the demo's fictional investors match no real listed person, and each
list parses to at least its floor of entries.
"""
import copy
import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, ROOT)
from charterbook_agent import cli, countries, download, match, memo, parse, sources  # noqa: E402

FX = os.path.join(HERE, "fixtures")
DEMO = os.path.join(FX, "DEMO.xml")
SUBJECTS = os.path.join(ROOT, "demo", "subjects_demo.json")


def index(demo=True):
    entries, used, fixture = cli.load_lists(FX, DEMO if demo else None)
    return match.Index(entries)


IX = None


def ix():
    global IX
    if IX is None:
        IX = index()
    return IX


class Parsers(unittest.TestCase):
    def test_un(self):
        pub, es = parse.parse_un(os.path.join(FX, "UN.xml"))
        self.assertEqual(pub, "2026-11-28")
        self.assertEqual([e.ref for e in es], ["XXi.001", "XXi.002", "XXi.003", "XXe.001"])
        self.assertEqual(es[0].names, ["QUENTARO VELLISK", "Quentaro Velisk"])
        self.assertEqual(es[0].dobs, [(1966, 1966, "1966-02-03")])
        self.assertEqual(es[1].dobs, [(1950, 1953, "")])
        self.assertEqual(es[2].dobs, [(1964, 1968, "")])  # APPROXIMATELY widened
        self.assertEqual(es[0].nat_codes, {"PT"})
        self.assertEqual(es[2].nat_codes, {"KP"})
        self.assertEqual(es[3].kind, "entity")
        self.assertEqual(es[3].names, ["GREYMANTLE TRADING", "Duskwater Commodities"])  # entity alias

    def test_ofac(self):
        pub, es = parse.parse_ofac(os.path.join(FX, "US-SDN.xml"), "US-SDN")
        self.assertEqual(pub, "2026-11-23")
        self.assertEqual(es[0].names, ["Halvard MOREQUIN", "Halvar MORQUIN"])
        self.assertEqual(es[0].dobs, [(1977, 1977, "1977-08-14")])
        self.assertEqual(es[0].addresses, [("ETH", "0x00000000000000000000000000000000000dEaD1")])
        self.assertEqual(es[0].nat_codes, {"IS", "NO"})  # nationality and citizenship
        self.assertEqual(es[1].kind, "entity")
        self.assertEqual((es[2].kind, es[2].nat_codes), ("entity", {"PA"}))  # vessel, registration
        self.assertEqual(es[3].dobs, [(1961, 1963, "")])  # a range keeps both ends

    def test_eu(self):
        pub, es = parse.parse_eu(os.path.join(FX, "EU-FSF.xml"))
        self.assertEqual(pub, "2026-11-27")
        self.assertEqual(es[0].names, ["Séverine Dravenholt"])
        self.assertEqual((es[0].kind, es[0].nat_codes), ("person", {"FR"}))
        self.assertEqual(es[0].dobs, [(1981, 1981, "1981-12-30")])
        self.assertEqual(es[1].kind, "entity")  # enterprise
        self.assertEqual(es[2].dobs, [(1956, 1965, ""), (1970, 1970, "")])  # circa range widened

    def test_uk(self):
        pub, es = parse.parse_uk(os.path.join(FX, "UK-SL.xml"))
        self.assertEqual(pub, "2026-11-26")
        self.assertEqual(es[0].names, ["Pellam Quist ARROWSMEAD"])
        self.assertEqual(es[0].dobs, [(1958, 1958, "")])
        self.assertEqual(es[0].nat_codes, {"MT"})
        self.assertEqual([e.kind for e in es], ["person", "entity", "entity"])  # ship is not a person

    def test_dob_forms(self):
        self.assertEqual(parse.parse_dob("circa 1960"), (1958, 1962, ""))
        self.assertEqual(parse.parse_dob("1955 to 1958"), (1955, 1958, ""))
        self.assertEqual(parse.parse_dob("01 Jan 1961 to 31 Dec 1963"), (1961, 1963, ""))
        self.assertEqual(parse.parse_dob("1958-1963"), (1958, 1963, ""))
        self.assertEqual(parse.parse_dob("12/03/1960"), (1960, 1960, "1960-03-12"))
        self.assertEqual(parse.parse_dob("01 Jan 1960"), (1960, 1960, "1960-01-01"))
        self.assertEqual(parse.parse_dob("1960-03-12"), (1960, 1960, "1960-03-12"))
        self.assertIsNone(parse.parse_dob(""))

    def test_unknown_format_refused(self):
        d = tempfile.mkdtemp()
        bad = os.path.join(d, "UK-SL.xml")
        with open(os.path.join(FX, "UK-SL.xml")) as f:
            body = f.read().replace("Designations", "Designationen")
        with open(bad, "w") as f:
            f.write(body)
        with self.assertRaises(parse.UnknownFormat):
            parse.parse_uk(bad)

    def test_uae_text(self):
        with open(os.path.join(FX, "AE-LTL_text.txt")) as f:
            es = parse.uae_entries(f.read())
        names = [e.names[0] for e in es]
        self.assertIn("ORLANDINOVERKESTRAVOLD", names)
        self.assertNotIn("KESTRAVOLD", names)  # the family-name cell is folded into its row
        self.assertEqual(es[names.index("ORLANDINOVERKESTRAVOLD")].family, "KESTRAVOLD")
        self.assertIn("NIGHTFERN TRADING HOUSE", names)
        self.assertTrue(all(e.ref.startswith("name ") for e in es))

    def test_uae_pdf_with_stub_tools(self):
        d = tempfile.mkdtemp()
        with open(os.path.join(FX, "AE-LTL_text.txt")) as f:
            text = f.read()
        for tool, body in (("pdftotext", "#!/bin/sh\ncat '%s'\n" % os.path.join(FX, "AE-LTL_text.txt")),
                           ("pdfinfo", "#!/bin/sh\necho 'CreationDate:    Tue May 12 23:28:25 2026 +04'\n")):
            p = os.path.join(d, tool)
            with open(p, "w") as f:
                f.write(body)
            os.chmod(p, 0o755)
        pdf = os.path.join(d, "AE-LTL.pdf")
        with open(pdf, "wb") as f:
            f.write(b"%PDF-1.7\n")
        old = os.environ["PATH"]
        os.environ["PATH"] = d + os.pathsep + old
        try:
            pub, es = parse.parse_uae_pdf(pdf)
        finally:
            os.environ["PATH"] = old
        self.assertEqual(pub, "2026-05-12")
        self.assertEqual(len(es), len(parse.uae_entries(text)))
        with open(pdf, "wb") as f:
            f.write(b"<html>")
        with self.assertRaises(parse.UnknownFormat):
            parse.parse_uae_pdf(pdf)


class Countries(unittest.TestCase):
    def test_codes(self):
        self.assertEqual(countries.code("Republic of Korea"), "KR")
        self.assertEqual(countries.code("Korea (Democratic People's Republic of)"), "KP")
        self.assertEqual(countries.code("Korea, Republic of"), "KR")
        self.assertEqual(countries.code("Niger"), "NE")
        self.assertEqual(countries.code("Nigeria"), "NG")
        self.assertEqual(countries.code("IRAN (ISLAMIC REPUBLIC OF)"), "IR")
        self.assertEqual(countries.code("gr"), "GR")
        self.assertEqual(countries.code("Freedonia"), "")


class Matching(unittest.TestCase):
    def test_ratio(self):
        self.assertEqual(match.ratio("kitten", "sitting"), 1 - 3 / 7)
        self.assertEqual(match.ratio("abc", "abc"), 1.0)
        self.assertEqual(match.ratio("abc", "xyz", 0.5), 0.0)
        self.assertAlmostEqual(match.ratio("mohammed", "muhammad"), 0.75)

    def test_normalise(self):
        self.assertEqual(match.tokens("Séverine  D'Arcy-Øster, Dr."), ["severine", "darcy", "oster"])
        self.assertEqual(match.tokens("Haji Abdul"), ["abdul"])
        self.assertEqual(match.Name("Mohamed al-Hassan").words, ["muhammad", "hasan"])
        self.assertEqual(match.skeleton("hussein"), match.skeleton("husain"))

    def test_word_order_and_letters(self):
        self.assertEqual(match.score(match.Name("Quentaro Vellisk"), match.Name("VELLISK, QUENTARO"))[0], 1.0)
        self.assertEqual(match.score(match.Name("Al Zarqan"), match.Name("ALZARQAN"))[0], 1.0)

    def test_shorter_form(self):
        s, route = match.score(match.Name("Pellam Arrowsmead"), match.Name("Pellam Quist ARROWSMEAD"))
        self.assertEqual(route, "word by word")
        self.assertAlmostEqual(s, match.SUBSET_PENALTY)

    def test_short_form_with_spelling_change(self):  # review I2
        s, _ = match.score(match.Name("Ahmad Ossamir"), match.Name("HASSAN TEVRIKAN AHMED OSSAMIR"))
        self.assertGreaterEqual(s, match.REFER)
        s, _ = match.score(match.Name("Hasan Ossamir"), match.Name("HASSAN TEVRIKAN AHMED OSSAMIR"))
        self.assertGreaterEqual(s, match.REFER)
        s, _ = match.score(match.Name("Hassan Osamir"), match.Name("HASSAN TEVRIKAN AHMED OSSAMIR"))
        self.assertGreaterEqual(s, match.REFER)  # one letter changed in a 7-letter word

    def test_sound_alike_word(self):  # review I2: vowels and doubled letters ignored
        self.assertLess(match.ratio("ossamir", "usamyr"), match.WORD_FLOOR)
        s, _ = match.score(match.Name("Tevrikan Usamyr"), match.Name("HASSAN TEVRIKAN AHMED OSSAMIR"))
        self.assertGreaterEqual(s, match.REFER)

    def test_initial(self):  # review I1, I2
        s, route = match.score(match.Name("Z. Kestrelmoor"), match.Name("Zorvan Kestrelmoor"))
        self.assertEqual(route, "word by word")
        self.assertGreaterEqual(s, match.REFER)
        self.assertLessEqual(s, match.INITIAL_CAP)
        self.assertEqual(match.score(match.Name("Q. Kestrelmoor"), match.Name("Zorvan Kestrelmoor"))[0] >= match.REFER, False)

    def test_one_word_name_does_not_match_a_longer_name(self):
        self.assertLess(match.score(match.Name("Kestrelmoor"), match.Name("Zorvan Kestrelmoor"))[0], match.REFER)

    def test_thresholds_exact(self):
        c = {"route": match.WHOLE[0], "score_bp": 9200, "whole_bp": 9200, "dob": "exact", "nationality": "unknown"}
        self.assertTrue(match.is_strong(c))
        c["whole_bp"] = 9199
        self.assertFalse(match.is_strong(c))
        self.assertEqual((match.bp(match.REFER), match.bp(match.STRONG)), (8500, 9200))

    def test_clean(self):
        rec, c, p = ix().screen({"name": "Tomas Varga Lindqvist", "kind": "person", "dob": "1979-11-20", "nationality": "Sweden"})
        self.assertEqual((rec, c, p), ("eligible", [], []))

    def test_near_match_cleared_by_dob(self):
        rec, c, _ = ix().screen({"name": "Ilaria Penhallow", "dob": "1984-03-02", "nationality": "Greece"})
        self.assertEqual(rec, "refer to the officer")
        self.assertEqual((c[0]["list"], c[0]["dob"]), ("DEMO", "differs"))
        self.assertNotIn("false positive", c[0]["note"])
        self.assertEqual(c[0]["note"], "No listed date or range holds the year of birth: probably another person; the officer may clear it.")

    def test_strong_match(self):
        rec, c, _ = ix().screen({"name": "Zorvan Kestrelmoor", "dob": "1971-04-09", "nationality": "Cyprus"})
        self.assertEqual((rec, c[0]["ref"], c[0]["dob"]), ("not eligible: restrict", "DEMO0002", "exact"))

    def test_differing_dob_never_strong(self):  # review I3
        rec, c, _ = ix().screen({"name": "Zorvan Kestrelmoor", "dob": "1990-01-01", "nationality": "Cyprus"})
        self.assertEqual(rec, "refer to the officer")
        rec, c, _ = ix().screen({"name": "Zorvan Kestrelmoor", "dob": "1972-04-09", "nationality": "Cyprus"})
        self.assertEqual((rec, c[0]["dob"], c[0]["priority"]), ("refer to the officer", "differs", "normal"))
        self.assertEqual(c[0]["note"], "The whole name agrees closely but no listed date or range holds the year of birth. The officer compares the documents before clearing.")

    def test_same_year_is_not_differs(self):  # review 2, I2
        for dob, level in (("1971-09-04", "day and month swapped"), ("1971-06-15", "same year")):
            rec, c, p = ix().screen({"name": "Zorvan Kestrelmoor", "kind": "person", "dob": dob, "nationality": "Cyprus"})
            self.assertEqual((rec, c[0]["dob"], c[0]["priority"], p), ("refer to the officer", level, "high", []))
            self.assertTrue(c[0]["note"].startswith("High priority: the whole name agrees and the year of birth is the same (%s)" % level))
            self.assertNotIn("false positive", c[0]["note"])

    def test_first_of_january_is_a_year_only(self):  # review 2, I3; review 3, I1
        # A declared 1 January is a year only: strong only with the nationality too.
        rec, c, _ = ix().screen({"name": "Zorvan Kestrelmoor", "kind": "person", "dob": "1971-01-01", "nationality": "Cyprus"})
        self.assertEqual((rec, c[0]["dob"]), ("not eligible: restrict", "match"))
        rec, c, _ = ix().screen({"name": "Zorvan Kestrelmoor", "kind": "person", "dob": "1971-01-01", "nationality": "Iceland"})
        self.assertEqual((rec, c[0]["dob"], c[0]["priority"]), ("refer to the officer", "match", "high"))
        rec, c, _ = ix().screen({"name": "Zorvan Kestrelmoor", "kind": "person", "dob": "1971-01-01", "nationality": "Atlantis"})
        self.assertEqual(rec, "refer to the officer")  # nationality not known: not strong
        e = parse.Entry(list="T", ref="T1", kind="person", names=["X"])
        e.dobs = [(1960, 1960, "1960-01-01")]
        self.assertEqual(match.dob_check("1960-01-01", e), "match")
        self.assertEqual(match.dob_check("1960-07-07", e), "match")  # a listed 1 January is a year only
        e.dobs = [(1950, 1965, "")]
        self.assertEqual(match.dob_check("1960-07-07", e), "wide range")
        e.dobs = [(1955, 1964, "")]
        self.assertEqual(match.dob_check("1960-07-07", e), "match")
        e.dobs = [(1960, 1960, "1960-07-07")]
        self.assertEqual(match.dob_check("1960-07-07", e), "exact")
        self.assertEqual(match.dob_check("1961-07-07", e), "differs")
        self.assertEqual(match.dob_check("", e), "not given")
        e.dobs = []
        self.assertEqual(match.dob_check("1960-07-07", e), "none listed")

    def test_only_whole_name_at_92_is_strong(self):  # review 2, I3; review 3, I1, I2
        base = {"route": match.ROUTES[2], "score_bp": 9900, "whole_bp": 9000, "dob": "exact", "nationality": "match"}
        self.assertFalse(match.is_strong(base))
        self.assertEqual(match.priority(base), "high")
        self.assertFalse(match.is_strong(dict(base, route=match.ROUTES[3])))
        self.assertTrue(match.is_strong(dict(base, whole_bp=9200)))  # word by word on top, the whole name at 92%
        w = dict(base, route=match.ROUTES[0], score_bp=9199, whole_bp=9199)
        self.assertFalse(match.is_strong(w))
        w = dict(w, score_bp=9900, whole_bp=9900)
        self.assertTrue(match.is_strong(w))
        self.assertFalse(match.is_strong(dict(w, nationality="differs")))
        self.assertTrue(match.is_strong(dict(w, nationality="unknown")))
        self.assertFalse(match.is_strong(dict(w, dob="match", nationality="unknown")))
        self.assertTrue(match.is_strong(dict(w, dob="match", nationality="match")))
        self.assertTrue(match.is_strong(dict(w, dob="wide range", nationality="match")))  # v5: as no date (agent review 4, m1)
        self.assertFalse(match.is_strong(dict(w, dob="wide range", nationality="unknown")))
        self.assertFalse(match.is_strong(dict(w, dob="same year")))
        self.assertFalse(match.is_strong(dict(w, dob="day and month swapped")))
        self.assertFalse(match.is_strong(dict(w, dob="not given")))
        self.assertTrue(match.is_strong(dict(w, dob="none listed", nationality="match")))
        self.assertFalse(match.is_strong(dict(w, dob="none listed", nationality="unknown")))
        for lvl in ("match", "wide range", "same year", "day and month swapped", "not given", "none listed"):
            self.assertEqual(match.priority(dict(w, dob=lvl, nationality="unknown")), "high", lvl)
        self.assertEqual(match.priority(dict(w, whole_bp=9199, score_bp=9199, dob="match")), "normal")

    def test_shorter_form_needs_exact_dob(self):  # review I3
        rec, _, _ = ix().screen({"name": "Pellam Arrowsmead", "nationality": "Malta"})
        self.assertEqual(rec, "refer to the officer")
        rec, _, _ = ix().screen({"name": "Pellam Arrowsmead", "dob": "1958-05-05", "nationality": "Malta"})
        self.assertEqual(rec, "refer to the officer")  # year only on the list: still referred

    def test_nationality_without_dob_on_list(self):
        rec, c, p = ix().screen({"name": "Severine Dravenholt", "kind": "person", "nationality": "France"})
        # The list has a date and the investor gave none: an input problem, never strong (review 2, m1).
        self.assertEqual((rec, c[0]["dob"], c[0]["priority"]), ("refer to the officer", "not given", "high"))
        self.assertEqual(p, ["no date of birth given for a person"])
        rec, c, p = ix().screen({"name": "Brannoch Velisaro", "kind": "person", "dob": "1966-03-03", "nationality": "Malta"})
        self.assertEqual((rec, c[0]["dob"], p), ("not eligible: restrict", "none listed", []))
        self.assertEqual(c[0]["note"], "Strong match: the whole name and the nationality agree; the list gives no date of birth.")
        rec, c, _ = ix().screen({"name": "Brannoch Velisaro", "kind": "person", "dob": "1966-03-03", "nationality": "Italy"})
        self.assertEqual((rec, c[0]["nationality"]), ("refer to the officer", "differs"))
        rec, c, _ = ix().screen({"name": "Severine Dravenholt", "dob": "1990-02-02", "nationality": "France"})
        self.assertEqual(rec, "refer to the officer")

    def test_nationality_by_code(self):  # review I4
        rec, c, _ = ix().screen({"name": "Hassan Tevrikan Ahmed Ossamir", "nationality": "Republic of Korea"})
        self.assertEqual((rec, c[0]["nationality"]), ("refer to the officer", "differs"))
        rec, c, _ = ix().screen({"name": "Hassan Tevrikan Ahmed Ossamir", "nationality": "North Korea"})
        self.assertEqual(c[0]["nationality"], "match")

    def test_approximate_dates_overlap(self):  # review I5
        rec, c, _ = ix().screen({"name": "Hassan Tevrikan Ahmed Ossamir", "dob": "1968-06-01"})
        self.assertEqual((rec, c[0]["dob"]), ("refer to the officer", "match"))  # a year only, no nationality: not strong
        rec, c, _ = ix().screen({"name": "Hassan Tevrikan Ahmed Ossamir", "dob": "1968-06-01", "nationality": "North Korea"})
        self.assertEqual((rec, c[0]["dob"]), ("not eligible: restrict", "match"))
        rec, c, _ = ix().screen({"name": "Ivetta Sorrelwick", "dob": "1963-06-01"})
        self.assertEqual(c[0]["dob"], "match")
        rec, c, _ = ix().screen({"name": "Corvin Ashgrove Malleck", "dob": "1960-06-01"})
        self.assertEqual(c[0]["dob"], "match")

    def test_unreadable_input_is_referred(self):  # review I1
        for subject in ({"name": "Зорван Кестрелмур"}, {"name": ""}, {"name": "Zorvan Kestrelmoor", "kind": "Persn"},
                        {"name": "Zorvan Кестрелмур"}, {"name": "Tomas Varga Lindqvist", "dob": "20/11/1979"}):
            rec, c, p = ix().screen(subject)
            self.assertEqual(rec, "refer to the officer", subject)
            self.assertTrue(p, subject)
        rec, _, p = ix().screen({"name": "Zorvan Kestrelmoor", "kind": "Individual", "dob": "1971-04-09", "nationality": "Cyprus"})
        self.assertEqual((rec, p), ("not eligible: restrict", []))  # kind spellings accepted

    def test_listed_source_address(self):
        rec, c, _ = ix().screen({"name": "Tomas Varga Lindqvist", "dob": "1979-11-20",
                                 "source_addresses": ["0x00000000000000000000000000000000000DEAD1"]})
        self.assertEqual(rec, "not eligible: restrict")
        self.assertTrue(c[0]["route"].startswith("source of funds"))

    def test_kinds(self):
        # No kind: screened against persons and entities, and referred (review 2, I1).
        rec, c, p = ix().screen({"name": "Blackfen Shipping Ltd"})
        self.assertEqual((rec, bool(c), p), ("refer to the officer", True, ["no kind given (person or entity): screened against both"]))
        self.assertEqual(ix().screen({"name": "Blackfen Shipping Ltd", "kind": "entity"})[0], "refer to the officer")
        for n in ("Northmarsh Holdings", "Saltmere Logistics", "Morning Wren", "Grey Heron", "Duskwater Commodities"):
            sub = {"name": n, "kind": "person", "dob": "1980-05-05", "nationality": "Sweden"}
            self.assertEqual(ix().screen(sub)[0], "eligible", n)  # companies and ships are not persons
            self.assertEqual(ix().screen({"name": n, "kind": "company"})[0], "refer to the officer", n)
            rec, c, _ = ix().screen({"name": n})
            self.assertEqual((rec, bool(c)), ("refer to the officer", True), n)

    def test_uae_given_and_family_name(self):
        with open(os.path.join(FX, "AE-LTL_text.txt")) as f:
            uae = parse.uae_entries(f.read())
        local = match.Index(uae)
        rec, c, _ = local.screen({"name": "Orlandino Kestravold", "dob": "1980-01-01"})
        self.assertEqual((rec, c[0]["route"]), ("refer to the officer", match.ROUTES[3]))
        self.assertEqual(local.screen({"name": "Kestravold Orlandino"})[0], "refer to the officer")  # letters/words routes
        self.assertEqual(local.screen({"name": "Tomas Kestravold", "kind": "person", "dob": "1980-01-01", "nationality": "Sweden"})[0], "eligible")

    def test_tampered_list_refused(self):
        d = tempfile.mkdtemp()
        for f in os.listdir(FX):
            shutil.copy(os.path.join(FX, f), d)
        with open(os.path.join(d, "UK-SL.xml"), "a") as f:
            f.write("<!-- changed -->")
        with self.assertRaises(SystemExit):
            cli.load_lists(d)

    def test_floor_applies_to_real_lists(self):  # review I6
        d = tempfile.mkdtemp()
        for f in os.listdir(FX):
            shutil.copy(os.path.join(FX, f), d)
        m = json.load(open(os.path.join(d, "manifest.json")))
        m["test_fixture"] = False
        json.dump(m, open(os.path.join(d, "manifest.json"), "w"))
        with self.assertRaises(SystemExit) as e:
            cli.load_lists(d)
        self.assertIn("fewer than", str(e.exception))
        with self.assertRaises(RuntimeError):
            download.check_count("UK-SL", 0, 0)
        download.check_count("UK-SL", 5000, 11000)
        with self.assertRaises(RuntimeError) as e:  # entries kept, names lost (review 2, m6)
            download.check_count("UK-SL", 5000, 10999)
        self.assertIn("names, fewer than 11000", str(e.exception))
        with self.assertRaises(RuntimeError):
            download.check_count("UN", 1008, 1612)  # the reviewer's renamed INDIVIDUAL_ALIAS
        with self.assertRaises(RuntimeError):
            download.check_count("US-SDN", 19629, 19629)  # the reviewer's renamed akaList
        self.assertEqual((sources.MIN_ENTRIES["UN"], sources.MIN_NAMES["UN"], sources.MIN_NAMES["US-SDN"]), (800, 2600, 31000))

    def test_public_source(self):
        eu = sources.by_code("EU-FSF")["url"]
        self.assertNotIn("token", download.public_source(eu))


class Memos(unittest.TestCase):
    def test_commitment(self):
        m = {"a": 1, "b": ["x", "é"]}
        salt, c = memo.commit(m)
        self.assertEqual((len(salt), len(c)), (64, 64))
        self.assertTrue(memo.verify({"memo": m, "salt": salt, "commitment": c}))
        m2 = copy.deepcopy(m)
        m2["a"] = 2
        self.assertFalse(memo.verify({"memo": m2, "salt": salt, "commitment": c}))
        self.assertNotEqual(memo.commit(m)[1], c)
        self.assertEqual(memo.commit({"b": ["x", "é"], "a": 1}, salt)[1], c)
        with self.assertRaises(TypeError):
            memo.canonical({"score": 0.9})

    def _run(self, subjects=SUBJECTS, lists=FX):
        out = os.path.join(tempfile.mkdtemp(), "run")
        cli.main(["screen", "--lists", lists, "--subjects", subjects, "--out", out, "--demo-list", DEMO])
        with open(os.path.join(out, "summary.json")) as f:
            return out, json.load(f)

    def test_screen_run(self):
        out, s = self._run()
        recs = {}
        for x in s["subjects"]:
            with open(os.path.join(out, x["id"] + ".json")) as f:
                r = json.load(f)
            self.assertTrue(memo.verify(r))
            self.assertEqual(r["commitment"], x["commitment"])
            recs[x["id"]] = r["memo"]["recommendation"]
            for ext in (".json", ".md"):
                self.assertEqual(stat.S_IMODE(os.stat(os.path.join(out, x["id"] + ext)).st_mode), 0o600)
        self.assertEqual(recs, {"inv-clean": "eligible", "inv-near": "refer to the officer",
                                "inv-listed": "not eligible: restrict", "sub-clean": "eligible"})
        self.assertNotIn("recommendation", json.dumps(s["subjects"]))  # outcomes stay in the memos
        self.assertNotIn("DEMO", [l["code"] for l in s["lists"]])
        self.assertTrue(s["test_fixture"])
        self.assertEqual([x.get("period") for x in s["subjects"]], [None, None, None, 2])
        b = s["batches"]["2"]
        self.assertEqual(b["batch"]["lists"], s["lists"])  # the batch commitment covers the lists
        self.assertEqual(memo.commit(b["batch"], b["salt"])[1], b["commitment"])
        self.assertEqual(stat.S_IMODE(os.stat(os.path.join(out, "summary.json")).st_mode), 0o600)

    def test_post_lines_exact(self):  # review I8
        out, s = self._run()
        r = subprocess.run([sys.executable, "-m", "charterbook_agent", "post", "--run", out, "--fund",
                            "gno.land/r/test/fund", "--master", "g1officer", "--dry-run"],
                           cwd=ROOT, capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        got = [l for l in r.stdout.splitlines() if l.startswith("CALL ")]
        want = ["CALL gno.land/r/test/fund PostListSnapshot %s %s %s" % (l["code"], l["published"], l["sha256"]) for l in s["lists"]]
        want += ["CALL gno.land/r/test/fund RecommendWallet %s %s" % (x["wallet"], x["commitment"]) for x in s["subjects"] if "wallet" in x]
        want += ["CALL gno.land/r/test/fund/nominee RecommendBatch 2 %s" % s["batches"]["2"]["commitment"]]
        self.assertEqual(got, want)

    def test_post_refuses_fixtures_live(self):
        out, _ = self._run()
        r = subprocess.run([sys.executable, "-m", "charterbook_agent", "post", "--run", out, "--fund",
                            "gno.land/r/test/fund", "--master", "g1officer"], cwd=ROOT, capture_output=True, text=True)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("test fixtures", r.stderr)

    def test_post_counts_failures(self):
        out, s = self._run()
        with open(os.path.join(out, "summary.json")) as f:
            summ = json.load(f)
        summ["test_fixture"] = False
        os.chmod(os.path.join(out, "summary.json"), 0o600)
        with open(os.path.join(out, "summary.json"), "w") as f:
            json.dump(summ, f)
        d = tempfile.mkdtemp()
        fake = os.path.join(d, "gnokey")
        with open(fake, "w") as f:  # refuses RecommendWallet, accepts the rest
            f.write("#!/bin/sh\ncat >/dev/null\ncase \"$*\" in *RecommendWallet*|*'PostListSnapshot -args UN '*) echo 'panic: refused'; exit 1;; esac\necho OK!\n")
        os.chmod(fake, 0o755)
        pw = os.path.join(d, "pass")
        with open(pw, "w") as f:
            f.write("x")
        r = subprocess.run([sys.executable, "-m", "charterbook_agent", "post", "--run", out, "--fund", "gno.land/r/test/fund",
                            "--master", "g1officer", "--gnokey", fake, "--pass-file", pw, "--home", d],
                           cwd=ROOT, capture_output=True, text=True)
        self.assertEqual(r.returncode, 1)
        self.assertIn("failures: 4", r.stdout)  # 3 wallets and the UN snapshot
        self.assertIn("panic: refused", r.stdout)

    def test_post_resumes_and_accepts_recorded_snapshot(self):  # review 2, I6 and V16
        out, s = self._run()
        with open(os.path.join(out, "summary.json")) as f:
            summ = json.load(f)
        summ["test_fixture"] = False
        with open(os.path.join(out, "summary.json"), "w") as f:
            json.dump(summ, f)
        d = tempfile.mkdtemp()
        calls = os.path.join(d, "calls.txt")
        fake = os.path.join(d, "gnokey")
        with open(fake, "w") as f:  # first run: wallets refused, the UN snapshot "already recorded"
            f.write("#!/bin/sh\ncat >/dev/null\necho \"$*\" >> %s\n"
                    "if [ -f %s/second ]; then echo OK!; exit 0; fi\n"
                    "case \"$*\" in *RecommendWallet*) echo 'panic: refused'; exit 1;;"
                    " *'PostListSnapshot -args UN '*) echo 'panic: snapshot already recorded'; exit 1;; esac\necho OK!\n" % (calls, d))
        os.chmod(fake, 0o755)
        pw = os.path.join(d, "pass")
        with open(pw, "w") as f:
            f.write("x")
        args = [sys.executable, "-m", "charterbook_agent", "post", "--run", out, "--fund", "gno.land/r/test/fund",
                "--master", "g1officer", "--gnokey", fake, "--pass-file", pw, "--home", d]
        r = subprocess.run(args, cwd=ROOT, capture_output=True, text=True)
        self.assertEqual(r.returncode, 1)
        self.assertIn("failures: 3", r.stdout)  # the 3 wallets; the recorded snapshot is not a failure
        self.assertEqual(stat.S_IMODE(os.stat(os.path.join(out, "posted.txt")).st_mode), 0o600)
        n1 = len(open(calls).read().splitlines())
        open(os.path.join(d, "second"), "w").close()
        r = subprocess.run(args, cwd=ROOT, capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stdout)
        self.assertIn("failures: 0", r.stdout)
        sent = open(calls).read().splitlines()[n1:]
        self.assertEqual(len(sent), 3)  # only the three wallets are sent again
        self.assertTrue(all("RecommendWallet" in c for c in sent))
        self.assertEqual(r.stdout.count("SKIP "), len(s["lists"]) + 1)

    def test_record_and_verify(self):
        d = tempfile.mkdtemp()
        rec = os.path.join(d, "officer", "inv-clean.json")
        r = subprocess.run([sys.executable, "-m", "charterbook_agent", "record", "--out", rec, "--role",
                            "compliance officer", "--text", "eligible; agent memo abc"], cwd=ROOT, capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertRegex(r.stdout.strip(), r"^[0-9a-f]{64}$")
        self.assertEqual(stat.S_IMODE(os.stat(rec).st_mode), 0o600)
        v = subprocess.run([sys.executable, "-m", "charterbook_agent", "verify", rec], cwd=ROOT, capture_output=True, text=True)
        self.assertIn("OK", v.stdout)

    def test_subject_needs_unique_ids(self):
        d = tempfile.mkdtemp()
        p = os.path.join(d, "s.json")
        with open(p, "w") as f:
            json.dump([{"id": "a", "wallet": "g1x", "name": "Tomas Varga"}, {"id": "a", "wallet": "g1y", "name": "Ilaria P"}], f)
        with self.assertRaises(SystemExit):
            cli.main(["screen", "--lists", FX, "--subjects", p, "--out", os.path.join(d, "run")])


@unittest.skipUnless(os.environ.get("CB_REAL_LISTS"), "set CB_REAL_LISTS to a downloaded lists folder")
class RealLists(unittest.TestCase):
    def test_fictional_investors_match_no_real_person(self):
        entries, _, fixture = cli.load_lists(os.environ["CB_REAL_LISTS"])
        self.assertFalse(fixture)
        index = match.Index(entries)
        with open(SUBJECTS) as f:
            for s in json.load(f):
                rec, c, p = index.screen(s)
                self.assertEqual((s["id"], rec, len(c), p), (s["id"], "eligible", 0, []))

    @unittest.skipUnless(shutil.which("pdftotext"), "needs pdftotext")
    def test_each_list_above_its_floor(self):
        d = os.environ["CB_REAL_LISTS"]
        for l in sources.LISTS:
            _, es = parse.parse(l["code"], l["parser"], os.path.join(d, l["file"]))
            self.assertGreaterEqual(len(es), sources.MIN_ENTRIES[l["code"]], l["code"])




class VFivePins(unittest.TestCase):
    """Agent review 4: entity countries, the UAE nationality cell, wide
    ranges, wording, and the breakages that passed the v4 suite."""

    def _ix(self, *entries):
        return match.Index(list(entries))

    def _e(self, ref, name, dobs=(), nats=(), kind="person", ctys=()):
        e = parse.Entry(list="T", ref=ref, kind=kind, names=[name])
        e.dobs = list(dobs)
        for n in nats:
            e.add_nationality(n)
        for c in ctys:
            e.add_country(c)
        return e

    def test_parsers_read_entity_countries(self):  # I1
        _, un = parse.parse_un(os.path.join(FX, "UN.xml"))
        self.assertEqual(un[3].countries, {"MT"})
        self.assertEqual(un[0].countries, set())  # persons: nationality only
        _, sdn = parse.parse_ofac(os.path.join(FX, "US-SDN.xml"), "US-SDN")
        by = {e.ref: e for e in sdn}
        self.assertEqual(by["900002"].countries, {"CY"})
        self.assertEqual(by["900003"].countries, {"PA"})  # a vessel's registration
        _, eu = parse.parse_eu(os.path.join(FX, "EU-FSF.xml"))
        self.assertEqual({e.ref: e for e in eu}["EU.999.2"].countries, {"GR"})  # "00" skipped
        _, uk = parse.parse_uk(os.path.join(FX, "UK-SL.xml"))
        by = {e.ref: e for e in uk}
        self.assertEqual(by["XXX0002"].countries, {"MT"})
        self.assertEqual((by["XXX0001"].countries, by["XXX0001"].nat_codes), (set(), {"MT"}))  # a person's address is not read

    def test_entity_strong_on_a_listed_address_country(self):  # I1
        e = self._e("E", "Blackfen Maritime Holdings", kind="entity", ctys=["Malta"])
        self.assertEqual(e.nat_codes, set())
        rec, c, _ = self._ix(e).screen({"name": "Blackfen Maritime Holdings", "kind": "entity", "nationality": "Malta"})
        self.assertEqual((rec, c[0]["nationality"], c[0]["note"]),
                         ("not eligible: restrict", "match", "Strong match: the whole name and the country agree (a company has no date of birth)."))
        rec, c, _ = self._ix(e).screen({"name": "Blackfen Maritime Holdings", "kind": "entity", "nationality": "Cyprus"})
        self.assertEqual((rec, c[0]["nationality"], c[0]["priority"]), ("refer to the officer", "differs", "high"))
        # Fixtures: the UN entity by its address country, the UK one too.
        rec, c, _ = ix().screen({"name": "Greymantle Trading", "kind": "entity", "nationality": "MLT"})
        self.assertEqual((rec, c[0]["ref"]), ("not eligible: restrict", "XXe.001"))
        rec, _, _ = ix().screen({"name": "Saltmere Logistics", "kind": "entity", "nationality": "Malta"})
        self.assertEqual(rec, "not eligible: restrict")
        # A person is never compared with an address country.
        p = self._e("P", "Tarn Velloway", kind="person", ctys=["Malta"])
        self.assertEqual(match.nat_check("MT", p), "unknown")

    def test_wide_range_with_nationality_is_strong(self):  # m1
        e = self._e("W", "Tarn Velloway", [(1975, 1995, "")], ["Malta"])
        rec, c, _ = self._ix(e).screen({"name": "Tarn Velloway", "kind": "person", "dob": "1985-06-15", "nationality": "Malta"})
        self.assertEqual((rec, c[0]["dob"]), ("not eligible: restrict", "wide range"))
        self.assertIn("a range of more than 10 years", c[0]["note"])
        rec, c, _ = self._ix(e).screen({"name": "Tarn Velloway", "kind": "person", "dob": "1985-06-15", "nationality": ""})
        self.assertEqual((rec, c[0]["priority"]), ("refer to the officer", "high"))

    def test_uae_nationality_cell(self):  # m1
        text = "\n".join(["1", "شخص إرهابي", "لبناني", "ORLANDINOVERKESTRAVOLD", "3/14/1980",
                          "2", "شخص إرهابي", "اتراإلما", "TOMASVELLINGHART", "5/20/1971",
                          "3", "شخص إرهابي", "-", "PELLAMARROWSMEADQUIST",
                          "4", "كيان إرهابي", "قطر", "NIGHTFERN TRADING HOUSE",
                          "5", "شخص إرهابي", "ايروس", "KESTRELMOORZORVAAN"])
        es = parse.uae_entries(text)
        self.assertEqual([(e.kind, e.nat_codes, e.countries) for e in es],
                         [("person", {"LB"}, set()), ("person", {"AE"}, set()), ("person", set(), set()),
                          ("entity", set(), {"QA"}), ("person", set(), set())])
        self.assertEqual(es[0].nationalities, ["Lebanon"])
        # Syria and Russia have the same letters: only the exact word counts.
        self.assertEqual([countries.arabic_code(w) for w in ("سوريا", "روسيا", "ايروس", "-", "")], ["SY", "RU", "", "", ""])
        rec, c, _ = self._ix(es[0]).screen({"name": "Orlandino Verkestravold", "kind": "person", "dob": "1980-03-14", "nationality": "Lebanon"})
        self.assertEqual(rec, "not eligible: restrict")

    def test_notes_whole_name_approximately(self):  # m2
        base = {"list": "T", "ref": "x", "kind": "person", "listed_name": "x", "route": match.ROUTES[2], "score_bp": 9300}
        c = dict(base, whole_bp=9167, dob="match", nationality="match")
        self.assertEqual(match.note(c), "The year of birth agrees (match); the whole name agrees only approximately (91.67%). The officer decides.")
        c = dict(base, whole_bp=8000, dob="exact", nationality="match")
        self.assertEqual(match.note(c), "High priority: the exact date of birth agrees; the name agrees only in part (a shorter form, an initial or a printed form).")  # N8
        c = dict(base, whole_bp=8800, dob="exact", nationality="match")
        self.assertEqual(match.note(c), "High priority: the exact date of birth agrees; the whole name agrees only approximately (88.00%).")

    def test_memo_shows_whole_name_score(self):  # m2
        cands = [{"list": "T", "ref": "R", "kind": "person", "listed_name": "x", "score_bp": 9647, "whole_bp": 9100,
                  "route": match.ROUTES[2], "dob": "exact", "nationality": "match", "priority": "high", "note": "n"}]
        m = {"subject": {"id": "x", "name": "x", "wallet": "g1x"}, "screened_at": "t", "recommendation": "refer to the officer",
             "input_problems": [], "lists": [], "candidates": cands, "thresholds": {"refer_bp": 8500}}
        md = memo.markdown({"memo": m, "commitment": "c", "salt": "s"})
        self.assertIn("| Score | Whole name | Route |", md)
        self.assertIn("| 96.47% | 91.00% | word by word |", md)

    def test_memo_high_priority_none_listed_beyond_50(self):  # N26
        cands = [{"list": "T", "ref": "N%d" % i, "kind": "person", "listed_name": "x", "score_bp": 9000, "whole_bp": 9000,
                  "route": match.ROUTES[0], "dob": "not given", "nationality": "unknown", "priority": "normal", "note": "n"} for i in range(60)]
        cands.append({"list": "T", "ref": "H", "kind": "person", "listed_name": "x", "score_bp": 9300, "whole_bp": 9300,
                      "route": match.ROUTES[0], "dob": "none listed", "nationality": "unknown", "priority": "high", "note": "n"})
        m = {"subject": {"id": "x", "name": "x", "wallet": "g1x"}, "screened_at": "t", "recommendation": "refer to the officer",
             "input_problems": [], "lists": [], "candidates": cands, "thresholds": {"refer_bp": 8500}}
        md = memo.markdown({"memo": m, "commitment": "c", "salt": "s"})
        self.assertIn("| high | T | H |", md)

    def test_letters_route_counts_for_whole_name(self):  # N1
        inv, cand = match.Name("Orlandino Ver Kestravold"), match.Name("ORLANDINOVERKESTRAVOLD")
        self.assertLess(match.ratio(inv.sorted, cand.sorted, match.REFER), match.STRONG)
        self.assertGreaterEqual(match.whole_score(inv, cand), match.STRONG)
        e = parse.uae_entries("\n".join(["1", "شخص إرهابي", "-", "ORLANDINOVERKESTRAVOLD", "3/14/1980"]))[0]
        rec, c, _ = self._ix(e).screen({"name": "Orlandino Ver Kestravold", "kind": "person", "dob": "1980-03-14", "nationality": "Malta"})
        self.assertEqual((rec, c[0]["dob"]), ("not eligible: restrict", "exact"))

    def test_first_of_month_and_january_dates(self):  # N11, N12
        for d in ("1974-01-15", "1974-05-01"):
            e = self._e("D", "Tarn Velloway", [(1974, 1974, d)])
            self.assertEqual(match.dob_check(d, e), "exact", d)
        e = self._e("J", "Tarn Velloway", [(1974, 1974, "1974-01-01")])
        self.assertEqual(match.dob_check("1974-01-01", e), "match")  # the 1 January placeholder

    def test_wide_range_before_a_near_date(self):  # N14
        for dobs in ([(1950, 1965, ""), (1960, 1960, "1960-03-03")], [(1960, 1960, "1960-03-03"), (1950, 1965, "")]):
            e = self._e("D", "Tarn Velloway", dobs)
            self.assertEqual(match.dob_check("1960-06-15", e), "wide range")  # in either order

    def test_entity_against_untyped_row(self):  # N16
        e = self._e("U", "Nightfern Trading House", [(1980, 1980, "1980-03-14")], kind="unknown")
        _, c, _ = self._ix(e).screen({"name": "Nightfern Trading House", "kind": "entity", "nationality": "Malta"})
        self.assertEqual(c[0]["dob"], "none listed")

    def test_more_folds_and_codes(self):  # N17, N18, N24
        self.assertEqual(("ĸ".translate(match.FOLD), "ƴ".translate(match.FOLD), "Ƴ".translate(match.FOLD)), ("k", "y", "y"))
        self.assertEqual(match.Name("Taĸo Ƴellin").letters, match.Name("Tako Yellin").letters)
        self.assertEqual(countries.code("SYR"), "SY")

    def test_uae_kinds_and_short_chunks(self):  # N19, N20, N21
        self.assertEqual(parse._uae_kind("ﺷﺨﺺ إرهابي"), "person")  # presentation forms
        self.assertEqual(parse._uae_kind("تنظيم إرهابي"), "entity")
        es = parse.uae_entries("\n".join(["1", "شخص إرهابي", "-", "ABC", "3/14/1980", "ORLANDINOVERKESTRAVOLD"]))
        self.assertEqual(es[0].dobs, [])  # the date follows a short chunk, not the names

    def test_uk_century_is_no_date(self):  # N23
        for s in ("15/08/19yy", "dd/mm/19yy"):
            self.assertIsNone(parse.parse_dob(s))

    @unittest.skipUnless(os.environ.get("CB_REAL_LISTS"), "needs CB_REAL_LISTS")
    def test_real_uae_kinds_by_table(self):  # N20
        path = os.path.join(os.environ["CB_REAL_LISTS"], "AE-LTL.pdf")
        _, es = parse.parse_uae_pdf(path)
        kinds = {}
        for e in es:
            kinds.setdefault(e.ref.split(",")[0], set()).add(e.kind)
        self.assertTrue(all(len(k) == 1 and "unknown" not in k for k in kinds.values()), kinds)
        self.assertEqual({k for ks in kinds.values() for k in ks}, {"person", "entity"})
        persons = [e for e in es if e.kind == "person"]
        self.assertGreater(sum(1 for e in persons if e.nat_codes) / len(persons), 0.9)

    @unittest.skipUnless(os.environ.get("CB_REAL_LISTS"), "needs CB_REAL_LISTS")
    def test_real_entities_have_countries(self):  # I1
        entries, _, _ = cli.load_lists(os.environ["CB_REAL_LISTS"])
        ents = [e for e in entries if e.kind == "entity"]
        self.assertGreater(sum(1 for e in ents if e.countries or e.nat_codes) / len(ents), 0.6)

if __name__ == "__main__":
    unittest.main()


class ReviewTwoPins(unittest.TestCase):
    """Pins for the breakages of agent review 2 (R2-I8): each value written
    out, not compared with the constant itself."""

    def test_word_floor_is_75(self):  # V1
        self.assertEqual(match.ratio("olaf", "olav", 0.75), 0.75)
        s, route = match.score(match.Name("Olaf Thorsen"), match.Name("Olav Brennick Thorsen"))
        self.assertEqual(route, "word by word")
        self.assertAlmostEqual(s, (0.75 * 4 + 7) / 11 * 0.97, places=9)

    def test_initial_cap_and_shorter_form_penalty_values(self):  # V2, V3
        s, _ = match.score(match.Name("Z. Kestrelmoor"), match.Name("Zorvan Kestrelmoor"))
        self.assertEqual(s, 0.90)
        s, route = match.score(match.Name("Pellam Arrowsmead"), match.Name("Pellam Joric Arrowsmead"))
        self.assertEqual((route, s), ("word by word", 0.97))

    def test_candidate_at_exactly_85(self):  # V6, V7
        listed = "Kestrelmoorvanholden"
        inv = "Kestrelmoorvanhxxxen"  # three letters changed in twenty
        self.assertEqual(match.ratio(listed.lower(), inv.lower(), 0.85), 0.85)
        e = parse.Entry(list="T", ref="T1", kind="person", names=[listed])
        rec, c, _ = match.Index([e]).screen({"name": inv, "kind": "person", "dob": "1970-02-02", "nationality": "Malta"})
        self.assertEqual((rec, c[0]["score_bp"]), ("refer to the officer", 8500))

    def test_initial_needs_a_long_word(self):  # V8
        self.assertEqual(match._words_route(match.Name("Z Kim"), match.Name("Zorvan Kim Lee")), 0.0)

    def test_sound_alike_needs_three_letters(self):  # V9
        self.assertEqual(match.word_score("ai", "a", "ia", "a"), match.ratio("ai", "ia", 0.75))

    def test_turkish_dotless_i(self):  # V10
        self.assertEqual(match.tokens("Yıldız"), ["yildiz"])

    def test_uae_longest_family_cell(self):  # V11
        text = "\n".join(["1", "ﺔﻴﺑﺮﻌﻟﺍ", "VOLD", "KESTRAVOLD", "ORLANDINOVERKESTRAVOLD", "3/14/1980", "2", "NIGHTFERN TRADING HOUSE"])
        es = parse.uae_entries(text)
        self.assertEqual([(e.ref, e.names, e.family) for e in es],
                         [("table 1, row 1", ["ORLANDINOVERKESTRAVOLD"], "KESTRAVOLD"),
                          ("table 1, row 2", ["NIGHTFERN TRADING HOUSE"], "")])
        self.assertEqual(es[0].dobs, [(1980, 1980, "1980-03-14")])

    def test_uae_rows_serials_and_dates(self):  # review 2, m9
        text = "\n".join(["1", "KESTRAVOLD", "ORLANDINOVERKESTRAVOLD", "4/5/1980", "2/2/2015", "(", "1", ")",
                          "2", "HALSTEADMIRRANBRUK", "BRUK", "1", "NIGHTFERN TRADING HOUSE"])
        es = parse.uae_entries(text)
        self.assertEqual([e.ref for e in es], ["table 1, row 1", "table 1, row 2", "table 2, row 1"])
        self.assertEqual(es[0].dobs, [(1980, 1980, "")])  # 4/5: order not certain, the year only
        self.assertEqual(es[1].family, "BRUK")

    def test_eu_circa_widened(self):  # V12, and a lone yearRangeTo (review 2, m5)
        d = tempfile.mkdtemp()
        p = os.path.join(d, "eu.xml")
        with open(p, "w") as f:
            f.write('<export generationDate="2026-11-27"><sanctionEntity euReferenceNumber="EU.T.1">'
                    '<subjectType code="person"/><nameAlias wholeName="Tarn Velloway"/>'
                    '<birthdate circa="true" birthdate="1970-05-05" year="1970"/>'
                    '<birthdate circa="false" yearRangeTo="1975"/></sanctionEntity></export>')
        _, es = parse.parse_eu(p)
        self.assertEqual(es[0].dobs, [(1968, 1972, ""), (1975, 1975, "")])

    def test_dates_month_year_and_century(self):  # V14, m5
        self.assertEqual(parse.parse_dob("Jan 1960"), (1960, 1960, ""))
        self.assertIsNone(parse.parse_dob("15/08/19yy"))  # a century is no date (review 3, I1)
        self.assertEqual(parse.un_note_dob("Nov. 1973"), (1973, 1973, ""))
        self.assertEqual(parse.un_note_dob("30-35 years old", "2011"), (1975, 1981, ""))
        self.assertIsNone(parse.un_note_dob("24/06/1402 (Hijri Calendar)"))

    def test_truncated_transfer_retried(self):  # V15
        import http.client as hc
        calls = []

        class R:
            def __enter__(self):
                return self

            def __exit__(self, *a):
                return False

            def read(self):
                return b"body"

            def geturl(self):
                return "https://example.test/x"

        def fake(req, timeout=0):
            calls.append(1)
            if len(calls) == 1:
                raise hc.IncompleteRead(b"par")
            return R()
        old_open, old_sleep = download.urllib.request.urlopen, download.time.sleep
        download.urllib.request.urlopen, download.time.sleep = fake, lambda s: None
        try:
            self.assertEqual(download._get("https://example.test/x"), (b"body", "https://example.test/x"))
        finally:
            download.urllib.request.urlopen, download.time.sleep = old_open, old_sleep
        self.assertEqual(len(calls), 2)

    def test_input_problems_in_the_memo(self):  # V17
        d = tempfile.mkdtemp()
        p = os.path.join(d, "s.json")
        with open(p, "w") as f:
            json.dump([{"id": "x", "wallet": "g1x", "name": "Tomas Varga Lindqvist"}], f)
        out = os.path.join(d, "run")
        cli.main(["screen", "--lists", FX, "--subjects", p, "--out", out])
        with open(os.path.join(out, "x.json")) as f:
            m = json.load(f)["memo"]
        self.assertIn("no kind given (person or entity): screened against both", m["input_problems"])
        self.assertEqual(m["recommendation"], "refer to the officer")
        md = open(os.path.join(out, "x.md")).read()
        self.assertIn("| Input problems | no kind given (person or entity): screened against both", md)

    def test_nationality_not_listed_is_unknown(self):  # V19, V20
        e = parse.Entry(list="T", ref="T1", kind="person", names=["X"])
        self.assertEqual(match.nat_check("CY", e), "unknown")
        c = {"route": match.ROUTES[0], "score_bp": 10000, "dob": "differs", "nationality": "match"}
        self.assertFalse(match.is_strong(c))

    def test_congo_codes(self):  # V21
        self.assertEqual([countries.code(x) for x in ("Congo", "Republic of the Congo", "DR Congo", "Congo (Democratic Republic)")],
                         ["CG", "CG", "CD", "CD"])
        self.assertEqual(countries.code("NA"), "")
        self.assertEqual(countries.code("Namibia"), "NA")

    def test_markdown_memo_rows(self):  # V22, review 2, I4
        cands = [{"list": "T", "ref": "T%d" % i, "kind": "person", "listed_name": "N%d" % i, "score_bp": 9000,
                  "route": match.ROUTES[0], "dob": "differs", "nationality": "unknown", "priority": "normal", "note": "n"}
                 for i in range(60)]
        cands += [{"list": "T", "ref": "D%d" % i, "kind": "person", "listed_name": "D%d" % i, "score_bp": 8600,
                   "route": match.ROUTES[2], "dob": "match", "nationality": "unknown", "priority": "normal", "note": "n"}
                  for i in range(3)]
        m = {"subject": {"id": "x", "name": "x", "wallet": "g1x"}, "screened_at": "t", "recommendation": "refer to the officer",
             "input_problems": [], "lists": [], "candidates": cands, "thresholds": {"refer_bp": 8500}}
        md = memo.markdown({"memo": m, "commitment": "c", "salt": "s"})
        rows = [l for l in md.splitlines() if l.startswith("| normal |")]
        self.assertEqual(len(rows), 50)
        self.assertIn("Showing 50 of 63 candidates", md)
        for i in range(3):
            self.assertIn("| D%d |" % i, md)  # date that agrees: always shown, wherever it sorts

    def test_root_checks_each_parser(self):  # V24-V26
        d = tempfile.mkdtemp()
        p = os.path.join(d, "x.xml")
        with open(p, "w") as f:
            f.write("<other/>")
        for fn in (lambda: parse.parse_ofac(p, "US-SDN"), lambda: parse.parse_un(p), lambda: parse.parse_eu(p), lambda: parse.parse_uk(p)):
            with self.assertRaises(parse.UnknownFormat):
                fn()


class VThreePins(unittest.TestCase):
    """Pins for the v3 rules found open by scripts/mutate_agent_v3.sh."""

    def test_initials_both_ways(self):
        self.assertEqual(match.word_score("z", "z", "zorvan", "zarvan"), 0.85)
        self.assertEqual(match.word_score("zorvan", "zarvan", "z", "z"), 0.85)
        self.assertEqual(match.word_score("q", "q", "zorvan", "zarvan"), 0.0)

    def test_entry_floor_alone(self):
        with self.assertRaises(RuntimeError) as e:
            download.check_count("UK-SL", 4999, 20000)
        self.assertIn("4999 entries", str(e.exception))

    def test_ratio_floor_rounding(self):
        self.assertEqual(match.ratio("abcdefghij", "abcdefghix", 0.9), 0.9)

    def test_month_year_range(self):
        self.assertEqual(parse.parse_dob("Jan 1960 to Mar 1962"), (1960, 1962, ""))

    def _p(self, **kw):
        base = {"name": "Tomas Varga Lindqvist", "kind": "person", "dob": "1979-11-20", "nationality": "Sweden"}
        base.update(kw)
        return match.validate(base)

    def test_input_checks(self):  # review 2, m1, m2, m3
        self.assertEqual(self._p(), [])
        self.assertEqual(self._p(nationality=""), ["no nationality given for a person"])
        self.assertEqual(self._p(nationality="NA"), ["no nationality given for a person"])
        self.assertEqual(self._p(nationality="Atlantis"), ["nationality 'Atlantis' is not recognised (use the country name or ISO code)"])
        self.assertEqual(self._p(dob="2026-02-31"), ["date of birth '2026-02-31' is not a real past date"])
        self.assertEqual(self._p(dob="2099-01-01"), ["date of birth '2099-01-01' is not a real past date"])
        self.assertEqual(self._p(source_addresses="0xabc"), ["source_addresses must be a list of addresses"])
        script = ["part of the name is in a script the lists are not searched in"]
        self.assertEqual(self._p(name="Ｚorvan Kestrelmoor"), script)   # fullwidth: not a Latin letter
        self.assertEqual(self._p(name="ƒerran Kestrelmoor"), ["the name has a Latin letter the agent cannot fold to a-z"])
        self.assertEqual(self._p(name="Pau Col·lell"), [])               # punctuation is dropped, not flagged
        self.assertEqual(self._p(name="Jean‐Luc Marchetti"), [])         # typographic hyphen
        self.assertEqual(self._p(name="Nguyễn Văn Thành"), [])           # Vietnamese
        self.assertEqual(self._p(name="Guðrún Ólafsdóttir"), [])
        self.assertEqual(match.tokens("Guðrún Əli Ħabib"), ["gudrun", "ali", "habib"])

    def test_address_string_still_checked(self):
        rec, c, p = ix().screen({"name": "Tomas Varga Lindqvist", "kind": "person", "dob": "1979-11-20", "nationality": "Sweden",
                                 "source_addresses": "0x00000000000000000000000000000000000DEAD1"})
        self.assertEqual(rec, "not eligible: restrict")
        self.assertEqual(p, ["source_addresses must be a list of addresses"])

    def test_joined_compound(self):  # review 2, I5
        s, route = match.score(match.Name("Abdulrahman Velloway"), match.Name("Abdul Rahman Jorin Velloway"))
        self.assertEqual(route, "word by word")
        self.assertGreaterEqual(s, match.REFER)
        self.assertEqual(match.Name("Abdulrahman").words, ["abd", "rahman"])
        self.assertEqual(match.Name("Abdullah").words, ["abdullah"])

    def test_same_length_word_by_word(self):  # review 2, I5
        s, route = match.score(match.Name("Kerl Oden"), match.Name("Karl Odin"))
        self.assertEqual((route, round(s, 4)), ("word by word", 0.9))

    def test_uae_one_edit_and_family_spellings(self):  # review 2, I5
        e = parse.Entry(list="AE-LTL", ref="table 1, row 1", kind="unknown", names=["ORLANDINOVERKESTRAVOLD"])
        e.family = "KESTRAVOLD"
        nm = match.Name(e.names[0])
        self.assertEqual(match.score(match.Name("Orlandeno Kestravold"), nm, e), (match.UAE_NEAR_SCORE, match.ROUTES[3]))
        y = parse.Entry(list="AE-LTL", ref="table 1, row 2", kind="unknown", names=["YOUSSEFORLANDKESTRAVOLD"])
        y.family = "KESTRAVOLD"
        self.assertEqual(match.score(match.Name("Yusuf Kestravold"), match.Name(y.names[0]), y), (match.UAE_NEAR_SCORE, match.ROUTES[3]))
        m = parse.Entry(list="AE-LTL", ref="table 1, row 3", kind="unknown", names=["MOHDORLANDKESTRAVOLD"])
        m.family = "KESTRAVOLD"
        # "Mohd" is printed for Muhammad: found only through the family's spellings.
        self.assertEqual(match.score(match.Name("Muhammad Kestravold"), match.Name(m.names[0]), m), (match.UAE_NEAR_SCORE, match.ROUTES[3]))

    def test_evidence_before_score(self):  # review 2, I4
        a = parse.Entry(list="T", ref="T-date", kind="person", names=["Torvald Brenan"])
        a.dobs = [(1990, 1990, "1990-03-03")]
        b = parse.Entry(list="T", ref="T-name", kind="person", names=["Torvald Brennen"])
        b.dobs = [(1950, 1950, "1950-03-03")]
        rec, c, _ = match.Index([b, a]).screen({"name": "Torvald Brennen", "kind": "person", "dob": "1990-03-03", "nationality": "Malta"})
        self.assertEqual([x["ref"] for x in c], ["T-date", "T-name"])
        self.assertGreater(c[1]["score_bp"], c[0]["score_bp"])

    def test_un_date_in_a_note(self):  # review 2, m5
        d = tempfile.mkdtemp()
        p = os.path.join(d, "un.xml")
        with open(p, "w") as f:
            f.write('<CONSOLIDATED_LIST dateGenerated="2026-11-28T00:00:00"><INDIVIDUALS><INDIVIDUAL>'
                    '<REFERENCE_NUMBER>TTi.001</REFERENCE_NUMBER><FIRST_NAME>Tarn</FIRST_NAME><SECOND_NAME>Velloway</SECOND_NAME>'
                    '<LISTED_ON>2011-05-05</LISTED_ON>'
                    '<INDIVIDUAL_DATE_OF_BIRTH><TYPE_OF_DATE>EXACT</TYPE_OF_DATE><NOTE>Nov. 1973</NOTE></INDIVIDUAL_DATE_OF_BIRTH>'
                    '<INDIVIDUAL_DATE_OF_BIRTH><TYPE_OF_DATE>APPROXIMATELY</TYPE_OF_DATE><NOTE>30-35 years old</NOTE></INDIVIDUAL_DATE_OF_BIRTH>'
                    '<INDIVIDUAL_DATE_OF_BIRTH><TYPE_OF_DATE>BETWEEN</TYPE_OF_DATE><FROM_YEAR>1960</FROM_YEAR><TO_YEAR>1962</TO_YEAR>'
                    '<NOTE>Approximately</NOTE></INDIVIDUAL_DATE_OF_BIRTH>'
                    '</INDIVIDUAL></INDIVIDUALS><ENTITIES/></CONSOLIDATED_LIST>')
        _, es = parse.parse_un(p)
        self.assertEqual(es[0].dobs, [(1973, 1973, ""), (1973, 1983, ""), (1958, 1964, "")])


class VFourPins(unittest.TestCase):
    """Agent review 3: the strong rule (I1, I2) and pins for the reviewer's
    breakages W1-W32 (I4)."""

    def _ix(self, *entries):
        return match.Index(list(entries))

    def _e(self, ref, name, dobs=(), nats=(), kind="person"):
        e = parse.Entry(list="T", ref=ref, kind=kind, names=[name])
        e.dobs = list(dobs)
        for n in nats:
            e.add_nationality(n)
        return e

    def test_demo_variant_full_name_is_strong(self):  # I2
        rec, c, _ = ix().screen({"name": "Zorvaan Kestrelmoor", "kind": "person", "dob": "1971-04-09", "nationality": "Cyprus"})
        self.assertEqual((rec, c[0]["route"], c[0]["note"]),
                         ("not eligible: restrict", "word by word", "Strong match: the whole name and the exact date of birth agree."))
        self.assertGreaterEqual(c[0]["whole_bp"], 9200)

    def test_year_window_rules(self):  # I1
        wide = self._e("W", "Tarn Velloway", [(1956, 1966, "")], ["Malta"])
        narrow = self._e("N", "Tarn Velloway", [(1960, 1962, "")], ["Malta"])
        for e, level in ((wide, "wide range"), (narrow, "match")):
            ixe = self._ix(e)
            rec, c, _ = ixe.screen({"name": "Tarn Velloway", "kind": "person", "dob": "1961-06-15", "nationality": "Iceland"})
            self.assertEqual((rec, c[0]["dob"], c[0]["priority"]), ("refer to the officer", level, "high"))
            rec, c, _ = ixe.screen({"name": "Tarn Velloway", "kind": "person", "dob": "1961-06-15", "nationality": "Malta"})
            self.assertEqual(rec, "not eligible: restrict")  # v5: a wide range with the nationality is strong too
        exact = self._e("X", "Tarn Velloway", [(1961, 1961, "1961-06-15")], ["Malta"])
        rec, c, _ = self._ix(exact).screen({"name": "Tarn Velloway", "kind": "person", "dob": "1961-06-15", "nationality": "Iceland"})
        self.assertEqual((rec, c[0]["priority"]), ("refer to the officer", "high"))  # nationality differs: never strong
        self.assertIn("the nationality differs", c[0]["note"])

    def test_listed_first_of_january_and_declared(self):  # I1
        e = self._e("J", "Tarn Velloway", [(1974, 1974, "1974-01-01")], [])
        for d in ("1974-06-15", "1974-01-01"):
            rec, c, _ = self._ix(e).screen({"name": "Tarn Velloway", "kind": "person", "dob": d, "nationality": "Malta"})
            self.assertEqual((rec, c[0]["dob"]), ("refer to the officer", "match"))  # no listed nationality: not strong
        x = self._e("K", "Tarn Velloway", [(1968, 1968, "1968-05-05")], ["Malta"])
        r1 = self._ix(x).screen({"name": "Tarn Velloway", "kind": "person", "dob": "1968-01-01", "nationality": "Iceland"})[0]
        r2 = self._ix(x).screen({"name": "Tarn Velloway", "kind": "person", "dob": "1968-06-15", "nationality": "Iceland"})[0]
        self.assertEqual((r1, r2), ("refer to the officer", "refer to the officer"))  # no inversion

    def test_entity_strong_on_name_and_country(self):  # m7
        e = self._e("E", "Blackfen Maritime Holdings", [], ["Malta"], kind="entity")
        rec, c, _ = self._ix(e).screen({"name": "Blackfen Maritime Holdings", "kind": "entity", "nationality": "Malta"})
        self.assertEqual((rec, c[0]["dob"]), ("not eligible: restrict", "none listed"))
        rec, c, _ = self._ix(e).screen({"name": "Blackfen Maritime Holdings", "kind": "entity", "nationality": "Cyprus"})
        self.assertEqual(rec, "refer to the officer")

    def test_evidence_order(self):  # W1-W4
        es = [self._e("differs", "Tarn Velloway", [(1950, 1950, "1950-03-03")]),
              self._e("other", "Tarn Velloway"),
              self._e("nat", "Tarn Velloway Brookes", [], ["Malta"]),
              self._e("near", "Tarn Veloway", [(1990, 1990, "1990-06-06")]),
              self._e("wide", "Tarn Veloway", [(1980, 1995, "")]),
              self._e("year", "Tarn Veloway", [(1990, 1990, "")]),
              self._e("exact", "Tarn Velowai", [(1990, 1990, "1990-03-03")], ["Iceland"])]
        rec, c, _ = self._ix(*es).screen({"name": "Tarn Velloway", "kind": "person", "dob": "1990-03-03", "nationality": "Malta"})
        order = [x["ref"] for x in c]
        self.assertEqual(order, ["exact", "year", "wide", "near", "nat", "other", "differs"])
        self.assertEqual([match.evidence_rank(x) for x in c], [2, 3, 4, 5, 6, 7, 8])
        self.assertEqual(match.evidence_rank({"route": "source of funds: listed ETH address", "dob": "n/a", "nationality": "n/a"}), 0)
        self.assertEqual(match.evidence_rank({"route": match.ROUTES[0], "score_bp": 10000, "whole_bp": 10000, "dob": "exact", "nationality": "match"}), 1)

    def test_date_level_ranks(self):  # W5, W6
        e = self._e("R", "X", [(1971, 1971, "1971-04-09"), (1971, 1971, "1971-02-02")])
        self.assertEqual(match.dob_check("1971-09-04", e), "day and month swapped")
        e.dobs.append((1970, 1972, ""))
        self.assertEqual(match.dob_check("1971-09-04", e), "match")

    def test_hasan_is_not_husain(self):  # W9
        e = self._e("H", "Ali Husain")
        rec, c, _ = self._ix(e).screen({"name": "Ali Hasan", "kind": "person", "dob": "1980-02-02", "nationality": "Malta"})
        self.assertEqual((rec, c), ("eligible", []))

    def test_uae_route_both_ways_and_skeleton(self):  # W10, W11
        e = parse.Entry(list="AE-LTL", ref="table 1, row 1", kind="unknown", names=["ORLANDINOVERKESTRAVOLD"])
        e.family = "KESTRAVOLD"
        self.assertEqual(match._uae_route(match.Name("Kestravold Orlandino"), e, match.Name(e.names[0])), match.UAE_FAMILY_SCORE)
        self.assertTrue(match._near("youssef", "yusuf"))
        self.assertFalse(match._near("youssef", "omar"))

    def test_notes(self):  # W12, W17
        w = {"route": match.ROUTES[0], "score_bp": 9900, "whole_bp": 9900, "nationality": "unknown"}
        self.assertEqual(match.note(dict(w, dob="exact")), "Strong match: the whole name and the exact date of birth agree.")
        self.assertEqual(match.note(dict(w, dob="not given")), "High priority: the whole name agrees; no date of birth was given to compare.")
        self.assertEqual(match.note(dict(w, dob="match", nationality="match")), "Strong match: the whole name, the year of birth and the nationality agree.")
        self.assertEqual(match.note(dict(w, dob="wide range")),
                         "High priority: the whole name agrees and the year of birth is inside a listed range of more than 10 years. The officer compares the documents.")

    def test_no_dates_on_either_side(self):  # W13
        self.assertEqual(match.dob_check("", self._e("N", "X")), "not given")

    def test_input_types_and_future_date(self):  # W14-W16
        import datetime
        soon = (datetime.date.today() + datetime.timedelta(days=31)).isoformat()
        p = match.validate({"name": "Tomas Varga Lindqvist", "kind": "person", "dob": soon, "nationality": "Sweden"})
        self.assertEqual(p, ["date of birth %r is not a real past date" % soon])
        p = match.validate({"name": "Tomas Varga Lindqvist", "kind": 1, "dob": "1979-11-20", "nationality": 5})
        self.assertIn("unknown kind 1 (use person or entity)", p)
        self.assertIn("the nationality is not text", p)
        rec, _, _ = ix().screen({"name": "Tomas Varga Lindqvist", "kind": 1, "dob": "1979-11-20", "nationality": 5})
        self.assertEqual(rec, "refer to the officer")
        self.assertEqual(match.validate({"name": "Tomas Varga", "kind": "person", "dob": "1899-05-05", "nationality": "Sweden"}),
                         ["date of birth '1899-05-05' is before 1900"])

    def test_memo_near_rows_and_order(self):  # W19, W20
        cands = [{"list": "T", "ref": "N%d" % i, "kind": "person", "listed_name": "N%d" % i, "score_bp": 9000, "whole_bp": 9000,
                  "route": match.ROUTES[0], "dob": "differs", "nationality": "unknown", "priority": "normal", "note": "n"}
                 for i in range(55)]
        near = [{"list": "T", "ref": "S%d" % i, "kind": "person", "listed_name": "S%d" % i, "score_bp": 8600, "whole_bp": 8600,
                 "route": match.ROUTES[2], "dob": lvl, "nationality": "unknown", "priority": "normal", "note": "n"}
                for i, lvl in enumerate(("same year", "day and month swapped", "wide range"))]
        allc = cands[:2] + cands[2:] + near  # the near rows after the first 50: still shown
        m = {"subject": {"id": "x", "name": "x", "wallet": "g1x"}, "screened_at": "t", "recommendation": "refer to the officer",
             "input_problems": [], "lists": [], "candidates": allc, "thresholds": {"refer_bp": 8500}}
        md = memo.markdown({"memo": m, "commitment": "c", "salt": "s"})
        refs = [l.split(" | ")[2] for l in md.splitlines() if l.startswith("| normal |")]
        self.assertEqual(len(refs), 50)
        self.assertEqual(refs[-3:], ["S0", "S1", "S2"])  # always shown, in the memo's order
        self.assertEqual(refs, [x["ref"] for x in allc if x["ref"] in refs])

    def test_uae_dates_serials_and_short_chunks(self):  # W22-W25, m5
        text = "\n".join(["1", "شخص إرهابي", "7/7/2010", "ALI", "KESTRAVOLD", "ORLANDINOVERKESTRAVOLD", "14/3/1980", "5", "2/2/2015",
                          "2", "كيان إرهابي", "NIGHTFERN TRADING HOUSE", "6/6/2018", "123", "6/6/2018"])
        es = parse.uae_entries(text)
        self.assertEqual([(e.ref, e.kind, e.names, e.dobs) for e in es],
                         [("table 1, row 1", "person", ["ORLANDINOVERKESTRAVOLD"], [(1980, 1980, "1980-03-14")]),
                          ("table 1, row 2", "entity", ["NIGHTFERN TRADING HOUSE"], [])])
        text2 = "\n".join(["1", "ORLANDINOVERKESTRAVOLD", "3/14/1980"])
        self.assertEqual(parse.uae_entries(text2)[0].dobs, [(1980, 1980, "1980-03-14")])

    def test_post_keyed_by_call(self):  # W29
        d = tempfile.mkdtemp()
        out = os.path.join(d, "run")
        subs = [{"id": "w%d" % i, "wallet": "g1w%d" % i, "name": "Tomas Varga Lindqvist", "kind": "person", "dob": "1979-11-20", "nationality": "Sweden"} for i in range(3)]
        p = os.path.join(d, "s.json")
        json.dump(subs, open(p, "w"))
        cli.main(["screen", "--lists", FX, "--subjects", p, "--out", out])
        summ = json.load(open(os.path.join(out, "summary.json")))
        summ["test_fixture"] = False
        json.dump(summ, open(os.path.join(out, "summary.json"), "w"))
        calls = os.path.join(d, "calls.txt")
        fake = os.path.join(d, "gnokey")
        with open(fake, "w") as f:  # only g1w1 refused the first time
            f.write("#!/bin/sh\ncat >/dev/null\necho \"$*\" >> %s\nif [ -f %s/second ]; then echo OK!; exit 0; fi\n"
                    "case \"$*\" in *g1w1*) echo 'panic: refused'; exit 1;; esac\necho OK!\n" % (calls, d))
        os.chmod(fake, 0o755)
        pw = os.path.join(d, "pass")
        open(pw, "w").write("x")
        args = [sys.executable, "-m", "charterbook_agent", "post", "--run", out, "--fund", "gno.land/r/test/fund",
                "--master", "g1officer", "--gnokey", fake, "--pass-file", pw, "--home", d]
        subprocess.run(args, cwd=ROOT, capture_output=True, text=True)
        n1 = len(open(calls).read().splitlines())
        open(os.path.join(d, "second"), "w").close()
        r = subprocess.run(args, cwd=ROOT, capture_output=True, text=True)
        sent = open(calls).read().splitlines()[n1:]
        self.assertEqual(len(sent), 1)
        self.assertIn("g1w1", sent[0])
        self.assertIn("failures: 0", r.stdout)

    def test_names_floor_counts_names(self):  # W31, W32
        es = [parse.Entry(list="UN", ref=str(i), names=["A B"]) for i in range(1008)]
        with self.assertRaises(RuntimeError):
            download.check_count("UN", 1008, es)
        es3 = [parse.Entry(list="UN", ref=str(i), names=["A B", "C D", "E F"]) for i in range(1008)]
        download.check_count("UN", 1008, es3)  # 3,024 names: above the floor, counted by name
        self.assertEqual(sources.MIN_NAMES["AE-LTL"], 250)

    def test_unsplit_words_tried(self):  # m6
        s, _ = match.score(match.Name("Abbubakar Jorin Velloway"), match.Name("Abubakar Velloway"))
        self.assertGreaterEqual(s, match.REFER)

    def test_more_latin_letters_fold(self):  # m1
        self.assertEqual(match.tokens("Kɔfi Ɛsi Ɓello Ɗanjuma Ƙasim Ŧor Mª"), ["kofi", "esi", "bello", "danjuma", "kasim", "tor", "ma"])
        self.assertEqual(match.validate({"name": "Kɔfi Mensa­​h", "kind": "person", "dob": "1979-11-20", "nationality": "GHA"}), [])

    def test_alpha3_and_names(self):  # m2
        self.assertEqual([countries.code(x) for x in ("GRC", "DEU", "ARE", "GBR", "FRA", "Bosnian", "Lao", "Puerto Rico")],
                         ["GR", "DE", "AE", "GB", "FR", "BA", "LA", "PR"])
