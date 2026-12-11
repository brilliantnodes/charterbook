#!/usr/bin/env bash
# Deliberate breakages of the screening agent v5: each must make a test fail.
# Includes the 17 of v1 and the 17 of agent review 1 (adapted), the reviewer's 26 of agent review 2
# (V1-V26, adapted), the v3 and v4 rules, agent review 4's 42 (R3-* and N*, adapted), and the v5
# rules (entity countries, the UAE nationality cell, wide ranges, notes and memo).
set -u
SRC=${SRC:-agent_v5}
caught=0; total=0
m() { # file sed-expression description
  local d; d=$(mktemp -d); cp -r "$SRC/charterbook_agent" "$SRC/tests" "$SRC/demo" "$d/"
  sed -i "$2" "$d/charterbook_agent/$1"
  if cmp -s "$SRC/charterbook_agent/$1" "$d/charterbook_agent/$1"; then echo "NOT APPLIED: $3"; rm -rf "$d"; return; fi
  total=$((total+1))
  if (cd "$d" && python3 -m unittest discover -s tests >/dev/null 2>&1); then echo "MISSED: $3"; else echo "caught: $3"; caught=$((caught+1)); fi
  rm -rf "$d"
}
# v1 set
m match.py 's/^REFER = 0.85/REFER = 0.99/' "referral threshold too high"
m match.py 's/^STRONG = 0.92/STRONG = 0.85/' "strong threshold lowered (R11)"
m match.py 's/if not unicodedata.combining(c)//' "accents not removed"
m match.py 's/    s2 = ratio(inv.letters, cand.letters, REFER)/    s2 = 0.0/' "letters-only comparison dropped"
m match.py 's/        score \*= SUBSET_PENALTY/        pass/' "no penalty for a shorter form"
m match.py 's/self.addresses.get(a.strip().lower(), \[\])/self.addresses.get(a.strip(), [])/' "address compare case-sensitive"
m match.py 's/                if e.kind != "unknown" and e.kind not in kinds:/                if False:/' "entities matched to persons"
m match.py 's/            if exact == inv_dob and not inv_jan1:/            if exact[:4] == inv_dob[:4]:/' "exact date ignored when years agree"
m match.py 's/t not in TITLES/True/' "titles kept"
m memo.py 's/bytes.fromhex(salt_hex) + canonical(obj)/canonical(obj)/' "commitment without salt"
m memo.py 's/sort_keys=True/sort_keys=False/' "memo JSON not canonical"
m cli.py 's/if download.sha256_file(path) != l\["sha256"\]:/if False:/' "changed list file accepted"
m cli.py 's/\[l for l in used if l\["code"\] != "DEMO"\]/used/' "synthetic list posted on chain"
m cli.py 's/O_EXCL, 0o600)/O_EXCL, 0o644)/' "memos readable by others (R9)"
m parse.py 's/return y, "%04d-%02d-%02d" % (y, int(m\[2\]), int(m\[1\]))/return y, "%04d-%02d-%02d" % (y, int(m[1]), int(m[2]))/' "UK day and month swapped"
m parse.py 's/            return (d\[0\] - APPROX, d\[0\] + APPROX, "")/            return (d[0], d[0], "")/' "circa dates not widened"
m parse.py 's/e.addresses.append((it.rsplit("-", 1)\[-1\].strip(), _text(i, "idNumber")))/pass/' "listed crypto addresses ignored"
# final review set (R1-R17) and the v2 fixes
m parse.py 's/_children(el, "INDIVIDUAL_ALIAS") + _children(el, "ENTITY_ALIAS")/_children(el, "INDIVIDUAL_ALIAS")/' "UN entity aliases dropped (R1)"
m parse.py 's/{"person": "person", "enterprise": "entity"}/{"person": "person"}/' "EU companies not entities (R2)"
m parse.py 's/"entity" if ie in ("entity", "ship") else "unknown"/"unknown"/' "UK entities and ships not entities (R3)"
m parse.py 's/elif it == "Nationality of Registration" and _text(i, "idCountry"):/elif False:/' "OFAC registration country ignored (R4)"
m parse.py 's/            continue  # a family-name cell/            pass/' "UAE family-name cells kept as names (R5)"
m cli.py 's/entry\["period"\] = int(s\["period"\])/entry["period"] = 0/' "batch period wrong (R6)"
m cli.py 's/    calls += \[(a.fund, "RecommendWallet", \[s\["wallet"\], s\["commitment"\]\], None)/    calls += [(a.fund, "RecommendWallet", [s["wallet"], summary["subjects"][0]["commitment"]], None)/' "wallets posted with the wrong commitment (R7)"
m cli.py 's/        if ok or (already and already in out):/        if True:/' "failed calls not counted (R8)"
m cli.py 's/            fails += 1$/            fails += 0/' "failed recommendations not counted"
m cli.py 's/batch = {"period": int(p), "subjects": sorted(cs), "lists": summary\["lists"\]}/batch = {"period": int(p), "subjects": sorted(cs)}/' "batch commitment without the lists (R10)"
m match.py 's/    if len(sw) < 2 or len(lw) < len(sw):/    if len(sw) < 1 or len(lw) < len(sw):/' "one-word names match longer names (R12)"
m match.py 's/    return "match" if inv_code in codes else "differs"/    return "differs"/' "nationality never matches (R13)"
m memo.py 's/salt_hex = salt_hex or secrets.token_hex(32)/salt_hex = salt_hex or "00" * 32/' "constant salt (R14)"
m memo.py 's/secrets.token_hex(32)/secrets.token_hex(4)/' "4-byte salt (R15)"
m download.py 's/    return url.split("?", 1)\[0\]/    return url/' "EU token kept in the manifest (R17)"
m match.py 's/        if cands or problems:/        if cands:/' "unreadable input found eligible (I1)"
m match.py 's/    elif not isinstance(kind, str) or kind.strip().lower() not in KINDS:/    elif False:/' "unknown kind accepted (I1)"
m match.py 's/    if sa == sb and len(sa) >= 3 and not (a in _FAMILIES and b in _FAMILIES):/    if False:/' "sound-alike words not matched (I2)"
m match.py 's/^TRANSLIT = .*/TRANSLIT = {}/' "transliteration families dropped (I2)"
m match.py 's/        return INITIAL_SCORE if b.startswith(a) else 0.0/        return 0.0/' "initials not matched (I2)"
m match.py 's/        score = min(score, INITIAL_CAP)/        pass/' "initials not capped below strong"
m match.py 's/    if entry.list != "AE-LTL" or len(inv.toks) < 2:/    if True:/' "UAE given and family name route dropped (I2)"
m countries.py 's/^KR South Korea|Republic of Korea|/KR South Korea|/' "Republic of Korea unmapped (I4)"
m parse.py 's/                    yf = int(c.get("yearRangeFrom") or c.get("yearRangeTo"))/                    yf = int(c.get("yearRangeTo") or c.get("yearRangeFrom"))/' "EU year range cut (I5)"
m parse.py 's/                    if r and (typ == "APPROXIMATELY" or "approx" in note.lower()):/                    if False:/' "UN approximate years exact (I5)"
m parse.py 's/        if a and b:/        if False:/' "OFAC date range cut (I5)"
m download.py 's/    if entries < floor:/    if False:/' "entry floor not enforced (I6)"
m parse.py 's/        if _local(el.tag) != expected:/        if False:/' "root element not checked (I6)"
m cli.py 's/    if summary.get("test_fixture") and not a.dry_run:/    if False:/' "fixture screenings posted on chain"
m memo.py 's/    _no_floats(obj)/    pass/' "floats allowed in memos (m4)"
m parse.py 's/    for listname in ("nationalityList", "citizenshipList"):/    for listname in ("nationalityList",):/' "OFAC citizenship ignored (m5)"
# agent review 2: the reviewer's set (V1-V26), adapted to v3 where the line changed
m match.py 's/^WORD_FLOOR = 0.75/WORD_FLOOR = 0.80/' "V1 per-word floor raised to 80%"
m match.py 's/^INITIAL_CAP = 0.90/INITIAL_CAP = 0.99/' "V2 initial cap raised to 99%"
m match.py 's/^SUBSET_PENALTY = 0.97/SUBSET_PENALTY = 1.0/' "V3 shorter-form penalty removed (constant)"
m match.py 's/^UAE_FAMILY_SCORE = 0.88/UAE_FAMILY_SCORE = 0.86/' "V4 UAE route score changed"
m match.py 's/    "hasan": "hassan hasen",/    "hasan": "hasen",/' "V5 Hassan no longer folded to Hasan"
m match.py 's/                if s < REFER:/                if s <= REFER:/' "V6 a candidate at exactly 85% dropped"
m match.py 's/    maxd = int((1.0 - floor) \* m + 1e-9)/    maxd = int((1.0 - floor) * m)/' "V7 ratio floor rounding guard removed"
m match.py 's/    if len(full_words) < 2 and not any(len(w) >= 4 for w in full_words):/    if False:/' "V8 an initial beside a short word allowed"
m match.py 's/    if sa == sb and len(sa) >= 3 and not/    if sa == sb and len(sa) >= 1 and not/' "V9 sound-alike for 1-2 letter skeletons"
m match.py 's/"ı": "i", //' "V10 Turkish dotless i not folded"
m parse.py 's/        e.family = max(fams, key=len) if fams else ""/        e.family = min(fams, key=len) if fams else ""/' "V11 UAE shortest family cell kept"
m parse.py 's/                        e.dobs.append((r\[0\] - w, r\[1\] + w, "") if circa else r)/                        e.dobs.append(r)/' "V12 EU circa on a full date or year not widened"
m parse.py 's/    m = re.fullmatch(r"(?:\[a-z\]{3} )?(\\d{4})", s)  # 1960, Jan 1960/    m = re.fullmatch(r"(\\d{4})", s)  # 1960/' "V14 OFAC Mon yyyy not read"
m download.py 's/        except (OSError, urllib.error.URLError, http.client.HTTPException):/        except (OSError, urllib.error.URLError):/' "V15 truncated transfer not retried"
m cli.py 's/        if ok or (already and already in out):/        if ok:/' "V16 snapshot already recorded counted as failure (resume of C)"
m cli.py 's/            "input_problems": problems,/            "input_problems": [],/' "V17 input problems left out of the memo"
# V19 (no listed nationality counts as a match) is equivalent: nat_check returns "unknown" first when the list gives none.
m countries.py 's/^CD Democratic Republic of the Congo|/CD Congo|Democratic Republic of the Congo|/' "V21 Congo mapped to DR Congo too"
m memo.py 's/^MEMO_ROWS = 50/MEMO_ROWS = 3/' "V22 markdown memo shows 3 candidates"
m parse.py 's/    _root_is(path, "sdnList")/    pass/' "V24 OFAC root not checked"
m parse.py 's/    _root_is(path, "CONSOLIDATED_LIST")/    pass/' "V25 UN root not checked"
m parse.py 's/    _root_is(path, "export")/    pass/' "V26 EU root not checked"
# v3 rules
m match.py 's/            if exact\[:4\] == inv_dob\[:4\]:/            if False:/' "same year treated as differs (R2-I2)"
m match.py 's/                elif exact\[5:7\] == inv_dob\[8:10\] and exact\[8:10\] == inv_dob\[5:7\]:/                elif False:/' "day and month swap not seen (R2-I2)"
m match.py 's/        return "not given"/        return "none listed"/' "no investor date read as none listed (R2-m1)"
m match.py 's/    elif is_person:/    elif False:/' "a person without a date of birth not referred (R2-m1)"
m match.py 's/        if is_person:/        if False:/' "a person without a nationality not referred"
m match.py 's/        elif not _real_past_date(dob):/        elif False:/' "impossible or future dates accepted (R2-m3)"
m match.py 's/    if not isinstance(addrs, list) or not all(isinstance(a, str) for a in addrs):/    if False:/' "source addresses as a string accepted (R2-m3)"
m match.py 's/            addrs = \[addrs\]  # still checked/            addrs = []  # still checked/' "a single address string not checked (R2-m3)"
m match.py 's/            if not unicodedata.name(ch, "").startswith("LATIN"):/            if False:/' "non-Latin letters let through (R2-m2)"
m match.py 's/            if not re.fullmatch("\[a-z\]+", t):/            if False:/' "Latin letters dropped silently (R2-m2)"
m match.py 's/        elif cat.startswith(("M", "P", "S")) or cat == "Nd":/        elif cat.startswith("M") or cat == "Nd":/' "typographic punctuation flagged (R2-m2)"
m match.py 's/    if kind is None or (isinstance(kind, str) and not kind.strip()):/    if False:/' "missing kind not referred (R2-I1)"
m match.py 's/        kinds = (kind,) if kind else ("person", "entity")/        kinds = (kind,) if kind else ("person",)/' "missing kind screened against persons only (R2-I1)"
m match.py 's/            return \[fold(p), rest\]/            return [t]/' "joined compounds not split (R2-I5)"
m match.py 's/    full_words = \[w for w in sw if len(w) > 1\]/    if len(lw) == len(sw) and not initials:\n        return 0.0\n    full_words = [w for w in sw if len(w) > 1]/' "same-length names not compared word by word (R2-I5)"
m match.py 's/        if _find_near(given, letters, end) >= 0:/        if False:/' "UAE given name with one edit not found (R2-I5)"
m match.py 's/        out.update(_FAMILIES\[c\].split())/        pass/' "UAE spellings of a family not tried (R2-I5)"
m match.py 's/    initials = sum(1 for w in sw if len(w) == 1) + sum(1 for w in lw if len(w) == 1)/    initials = sum(1 for w in sw if len(w) == 1)/' "initial in the longer name not capped"
m match.py 's/        cands.sort(key=lambda c: (evidence_rank(c), -c\["score_bp"\], c\["list"\], c\["ref"\]))/        cands.sort(key=lambda c: (-c["score_bp"], c["list"], c["ref"]))/' "candidates sorted by score only (R2-I4)"
m cli.py 's/        if key in done:/        if False:/' "post sends again what landed (R2-I6)"
m countries.py 's/    if _key(t) in NOT_GIVEN:/    if False:/' "NA read as Namibia (R2-m4)"
m parse.py 's/        if re.fullmatch(r"\\d{1,3}", t) and not bracketed:/        if re.fullmatch(r"\\d{1,3}", t):/' "UAE (1) read as a serial number (R2-m9)"
m parse.py 's/            elif 1 <= a <= 12 and 1 <= b <= 12:/            elif False:/' "UAE uncertain date dropped (R2-m9)"
m parse.py 's/                        r = un_note_dob(note, listed)/                        r = None/' "UN dates in a note dropped (R2-m5)"
m sources.py 's/^MIN_NAMES = {"UN": 2600/MIN_NAMES = {"UN": 1000/' "UN names floor lowered (R2-m6)"
m download.py 's/    if n < sources.MIN_NAMES\[code\]:/    if False:/' "names floor not enforced (R2-m6)"

# v4: a second form, exact Python text replaced once (from agent review 3's script)
p() { # file old new description
  local d; d=$(mktemp -d); cp -r "$SRC/charterbook_agent" "$SRC/tests" "$SRC/demo" "$d/"
  python3 - "$d/charterbook_agent/$1" "$2" "$3" <<'PY' || { echo "NOT APPLIED: $4"; rm -rf "$d"; return; }
import sys
f, old, new = sys.argv[1:4]
s = open(f).read()
if s.count(old) != 1: sys.exit(1)
open(f, "w").write(s.replace(old, new))
PY
  total=$((total+1))
  if (cd "$d" && python3 -m unittest discover -s tests >/dev/null 2>&1); then echo "MISSED: $4"; else echo "caught: $4"; caught=$((caught+1)); fi
  rm -rf "$d"
}
p match.py '    if whole_bp(c) < bp(STRONG) or c["nationality"] == "differs":' '    if whole_bp(c) < bp(STRONG):' "v4: strong although the nationality differs (R3-I1)"
p match.py '    if c["dob"] in ("match", "none listed", "wide range"):
        return c["nationality"] == "match"' '    if c["dob"] in ("match", "none listed", "wide range"):
        return True' "v4: a year or no listed date strong without the nationality (R3-I1)"
p match.py '            r = "match" if yt - yf + 1 <= WIDE_YEARS else "wide range"' '            r = "match"' "v4: a wide range read as a year match (R3-I1)"
p match.py 'WIDE_YEARS = 10' 'WIDE_YEARS = 20' "v4: wide-range limit 20 years (R3-I1)"
p match.py '        if exact and exact[5:] != "01-01":' '        if exact:' "v4: a listed 1 January read as a full date (R3-I1)"
p match.py '                if inv_jan1:
                    r = "match"' '                if False:
                    r = "match"' "v4: a declared 1 January compared as a full date (R3-I1)"
p parse.py '        return None  # UK "15/08/19yy"' '        return (1900, 1999, "")  # UK "15/08/19yy"' "v4: 19yy read as a century (R3-I1)"
p match.py '    if whole_bp(c) < bp(STRONG) or' '    if c["score_bp"] < bp(STRONG) or c["route"] not in WHOLE or' "v4: strong needs the top route to be the whole name (R3-I2)"
p match.py '                if w > whole.get(key, 0.0):' '                if False:' "v4: the whole-name score not kept (R3-I2)"
p match.py '                    level = "none listed" if kind == "entity" else dob_check(dob, e)' '                    level = dob_check(dob, e)' "v4: entities compared on dates of birth (R3-m7)"
p match.py '    if c["dob"] == "differs":
        return 8' '    if c["dob"] == "differs":
        return 7' "W1 evidence rank: a differing date ranked with the rest"
p match.py '"exact": 2, "match": 3' '"exact": 3, "match": 2' "W2 evidence rank: a year before an exact date"
p match.py '    if c["nationality"] == "match":
        return 6' '    if c["nationality"] == "match":
        return 7' "W3 evidence rank: nationality not ranked"
p match.py '"day and month swapped": 3, "same year": 2' '"day and month swapped": 2, "same year": 3' "W5 date levels: same year before day and month swapped"
p match.py 'rank = {"match": 5,' 'rank = {"match": 1,' "W6 date levels: a year below near dates"
p match.py '    if c["dob"] == "not given":
        return "High priority' '    if c["dob"] == "not given":
        return "Priority' "W12 note: no date given not called high priority"
p match.py '            return "Strong match: the whole name and the exact date of birth agree."' '            return "Strong match: name and date agree."' "W17 note: strong exact-date wording"
p match.py '    if whole_bp(c) >= bp(STRONG) and c["dob"] in' '    if whole_bp(c) >= bp(REFER) and c["dob"] in' "W18 high priority from 85% instead of 92%"
p memo.py 'c["dob"] in ("exact", "match", "wide range", "same year", "day and month swapped")' 'c["dob"] in ("exact", "match")' "W19 memo: near dates and wide ranges not always shown"
p parse.py '        if m and not prev_latin:
            continue' '        if False:
            continue' "v4: UAE dates not after the names kept (R3-m5)"
p parse.py '        if r["dates"] and e.kind != "entity":' '        if r["dates"]:' "v4: UAE organisations given a birth date (R3-m5)"
p parse.py '        e = Entry("AE-LTL", "table %d, row %d" % row, r["kind"] or "unknown")' '        e = Entry("AE-LTL", "table %d, row %d" % row, "unknown")' "v4: UAE kind not read (R3-m5)"
p match.py '        s3 = max(s3, _words_route(iu, cu), _words_route(cu, iu))' '        pass' "v4: unsplit words not tried (R3-m6)"
p match.py '"ɔ": "o", ' '' "v4: open o not folded (R3-m1)"
p match.py '"\u00ad": "", ' '' "v4: soft hyphen not dropped (R3-m1)"
p match.py '                return FOLD_PROBLEM' '                return SCRIPT_PROBLEM' "v4: the fold problem worded as another script (R3-m1)"
p countries.py '    if len(t) == 3 and t.upper() in ALPHA3 and ALPHA3[t.upper()] in CODES:' '    if False:' "v4: alpha-3 codes not read (R3-m2)"
p match.py '        if isinstance(dob, str) and re.fullmatch(r"1[0-8]\d{2}-\d{2}-\d{2}", dob):' '        if False:' "v4: dates before 1900 worded as malformed (R3-m2)"
p download.py '    n = names if isinstance(names, int) else sum(len(e.names) for e in names)' '    n = names if isinstance(names, int) else len(names)' "W31 names floor counts entries"
# ---- review 3's breakages not in mutate_agent_v4.sh, adapted to v4
p match.py '        return 0
    if is_strong(c):' '        return 8
    if is_strong(c):' "R3-W4 evidence rank: a listed wallet sorted last"
p match.py 'and len(sa) >= 3 and not (a in _FAMILIES and b in _FAMILIES)' 'and len(sa) >= 3' "R3-W9 sound-alike across two name families (hasan/husain)"
p match.py '    for given, family in ((inv.toks[0], inv.toks[-1]), (inv.toks[-1], inv.toks[0])):' '    for given, family in ((inv.toks[0], inv.toks[-1]),):' "R3-W10 UAE route: investor names one way only"
p match.py ' or skeleton(a) == skeleton(b)
' '
' "R3-W11 UAE near: skeleton rule dropped"
p match.py '    if not inv_dob:
        return "not given"
    if not entry.dobs:
        return "none listed"' '    if not entry.dobs:
        return "none listed"
    if not inv_dob:
        return "not given"' "R3-W13 no investor date and no listed date read as none listed"
p match.py '    elif not isinstance(kind, str) or kind.strip().lower() not in KINDS:' '    elif isinstance(kind, str) and kind.strip().lower() not in KINDS:' "R3-W14 a kind that is not text accepted"
p match.py '    return v <= datetime.date.today()' '    return v <= datetime.date.today() + datetime.timedelta(days=400)' "R3-W16 dates up to 400 days ahead accepted"
p memo.py '        shown.sort(key=cands.index)' '        pass' "R3-W20 memo rows not in evidence order"
p memo.py '"Showing %d of %d candidates' '"%d of %d candidates' "R3-W21 memo: Showing wording"
p parse.py '            elif 1 <= b <= 12 < a <= 31:
                r["dates"].append("%s-%02d-%02d" % (m[3], b, a))' '            elif 1 <= b <= 12 < a <= 31:
                r["dates"].append(m[3])' "R3-W22 UAE d/m/y date kept as a year"
p parse.py '            elif 1 <= b <= 12 < a <= 31:
                r["dates"].append("%s-%02d-%02d" % (m[3], b, a))' '            elif 1 <= b <= 12 < a <= 31:
                r["dates"].append("%s-%02d-%02d" % (m[3], a, b))' "R3-W23 UAE d/m/y read as m/d"
p parse.py '            if n == prev + 1 and table:' '            if n == prev + 1 or (n > prev and table):' "R3-W24 UAE number above the next serial taken as a serial"
p parse.py '            elif len(key) >= 6:
                names.append(chunk)' '            elif len(key) >= 3:
                names.append(chunk)' "R3-W25 UAE 3-letter chunks kept as names"
p parse.py '    years = [int(y) for y in re.findall(r"\b(1[7-9]\d{2}|20\d{2})\b", n)]' '    years = [int(y) for y in re.findall(r"\b(\d{4})\b", n)]' "R3-W27 UN note: Hijri years read"
p cli.py '            done = {line.rstrip("\n") for line in f if line.strip()}' '            done = {line.rstrip("\n").split(" ")[0] for line in f if line.strip()}' "R3-W29 posted.txt keyed by function"
p sources.py '"AE-LTL": 250,' '"AE-LTL": 25,' "R3-W32 UAE names floor lowered to 25"
# ---- new, against the v4 changes
p match.py '    return max(ratio(inv.sorted, cand.sorted, REFER), ratio(inv.letters, cand.letters, REFER))' '    return ratio(inv.sorted, cand.sorted, REFER)' "N1 whole-name score: letters route dropped"
p match.py '    return c.get("whole_bp", c["score_bp"] if c["route"] in WHOLE else 0)' '    return c["score_bp"]' "N2 strong decided by the top score of any route (I2 reversed)"
p match.py '                if w > whole.get(key, 0.0):
                    whole[key] = w' '                if s > whole.get(key, 0.0):
                    whole[key] = s' "N3 whole_bp kept from the top score, not the whole name"
p match.py '            r = "match" if yt - yf + 1 <= WIDE_YEARS else "wide range"' '            r = "match" if yt - yf <= WIDE_YEARS else "wide range"' "N4 an 11-year range read as a year match"
p match.py '    if whole_bp(c) >= bp(STRONG) and c["dob"] in ("match", "wide range", "none listed", "not given") + DOB_NEAR:' '    if whole_bp(c) >= bp(STRONG) and c["dob"] in ("match", "none listed", "not given") + DOB_NEAR:' "N5 a wide range not high priority"
p match.py '    if whole_bp(c) >= bp(STRONG) and c["dob"] in ("match", "wide range", "none listed", "not given") + DOB_NEAR:' '    if whole_bp(c) >= bp(STRONG) and c["dob"] in ("match", "wide range", "not given") + DOB_NEAR:' "N6 no listed date not high priority"
p match.py '        return "Strong match: the whole name and the nationality agree; the list gives no date of birth."' '        return "Strong match."' "N7 note: strong on name and nationality reworded"
p match.py '        return "High priority: the exact date of birth agrees; %s." % part' '        return "The exact date of birth agrees."' "N8 note: exact date with part of the name reworded"
p match.py '    if whole_bp(c) < bp(STRONG) or c["nationality"] == "differs":' '    if whole_bp(c) <= bp(STRONG) or c["nationality"] == "differs":' "N9 strong needs more than 92% (boundary)"
p match.py '    if c["dob"] == "exact":
        return True
    if c["dob"] in ("match", "none listed", "wide range"):' '    if c["dob"] == "exact":
        return c["nationality"] == "match"
    if c["dob"] in ("match", "none listed", "wide range"):' "N10 an exact date strong only with the nationality agreeing"
p match.py '        if exact and exact[5:] != "01-01":' '        if exact and exact[5:7] != "01":' "N11 every January date read as a year only"
p match.py '    inv_jan1 = inv_dob[5:] == "01-01"' '    inv_jan1 = inv_dob[8:] == "01"' "N12 every declared 1st of a month read as a year only"
p match.py '    order = {"exact": 2, "match": 3, "wide range": 4,' '    order = {"exact": 2, "match": 3, "wide range": 6,' "N13 evidence rank: wide range after the nationality"
p match.py 'rank = {"match": 5, "wide range": 4, "day and month swapped": 3,' 'rank = {"match": 5, "wide range": 2, "day and month swapped": 3,' "N14 date levels: a near date preferred to a wide range"
p match.py '        s3 = max(s3, _words_route(iu, cu), _words_route(cu, iu))' '        s3 = max(s3, _words_route(iu, cu))' "N15 unsplit words tried one way only"
p match.py '                    level = "none listed" if kind == "entity" else dob_check(dob, e)' '                    level = "none listed" if kind == "entity" and e.kind == "entity" else dob_check(dob, e)' "N16 an entity against an untyped row compared on dates"
p match.py '"ĸ": "k", ' '' "N17 kra not folded"
p match.py '"ƴ": "y", "Ƴ": "y", ' '' "N18 hooked y not folded"
p parse.py '    t = unicodedata.normalize("NFKC", line)' '    t = line' "N19 UAE kind: presentation forms not folded"
p parse.py 'UAE_ENTITY = ("كيان", "تنظيم")' 'UAE_ENTITY = ("كيان",)' "N20 UAE kind: organisation (tanzim) rows not entities"
p parse.py '        prev_latin = bool(_latin_chunks(line)) and len(re.sub(r"[^A-Za-z]", "", t)) >= 6' '        prev_latin = bool(_latin_chunks(line))' "N21 UAE: a date after a short Latin chunk read as a birth date"
p parse.py '        if r["dates"] and e.kind != "entity":' '        if r["dates"] and e.kind == "person":' "N22 UAE: untyped rows get no birth date"
p countries.py 'SY SYR ' '' "N24 alpha-3 SYR not read"
p match.py '    if c["dob"] == "wide range":
        return "High priority: the whole name agrees and the year of birth is inside a listed range of more than 10 years. The officer compares the documents."' '    if c["dob"] == "wide range":
        return "Strong match: wide range."' "N25 note: wide range called strong"
p memo.py 'c.get("priority") == "high" or ' '' "N26 memo: high-priority rows not always shown"
# ---- the v5 rules
p parse.py '                if kind == "entity":
                    for a in _children(el, "ENTITY_ADDRESS"):' '                if False:
                    for a in _children(el, "ENTITY_ADDRESS"):' "v5: UN entity address countries not read (R4-I1)"
p parse.py '            if e.kind == "entity":
                for al in _children(el, "addressList"):' '            if False:
                for al in _children(el, "addressList"):' "v5: OFAC entity address countries not read (R4-I1)"
p parse.py '            elif ct == "address" and kind == "entity":' '            elif False:' "v5: EU entity address countries not read (R4-I1)"
p parse.py '                elif dt == "AddressCountry" and e.kind == "entity":' '                elif dt == "AddressCountry":' "v5: UK person addresses read as countries (R4-I1)"
p match.py '    if entry.kind == "entity":
        codes = codes | entry.countries' '    if True:
        codes = codes | entry.countries' "v5: persons compared with address countries (R4-I1)"
p match.py '    if entry.kind == "entity":
        codes = codes | entry.countries' '    if False:
        codes = codes | entry.countries' "v5: entity countries not compared (R4-I1)"
p match.py '    if c["dob"] in ("match", "none listed", "wide range"):' '    if c["dob"] in ("match", "none listed"):' "v5: a wide range with the nationality not strong (R4-m1)"
p match.py '    if c["dob"] in ("match", "none listed", "wide range"):
        return c["nationality"] == "match"' '    if c["dob"] in ("match", "none listed", "wide range"):
        return c["nationality"] != "differs"' "v5: wide range or no date strong without the nationality (R4-m1)"
p parse.py '            r["nat"] = countries.arabic_code(t)' '            r["nat"] = ""' "v5: UAE nationality cell not read (R4-m1)"
p parse.py '        if r["kind"] and r["nat"] is None:' '        if r["kind"]:' "v5: UAE nationality taken from any later line (R4-m1)"
p countries.py '    return AR_EXACT.get(n) or AR.get(_ar_key(cell), "")' '    return AR_EXACT.get(n, "")' "v5: UAE reordered letters not read (R4-m1)"
p countries.py 'for _k in _AMBIGUOUS:
    del AR[_k]' 'for _k in []:
    del AR[_k]' "v5: Syria and Russia confused by their letters (R4-m1)"
p parse.py '                e.add_country("", r["nat"])' '                e.add_nationality("", r["nat"])' "v5: a UAE organisation's country as a nationality (R4-m1)"
p match.py '    if whole_bp(c) >= bp(REFER):' '    if whole_bp(c) >= bp(STRONG):' "v5: approximate whole-name wording only at 92% (R4-m2)"
p memo.py '                "%.2f%%" % (c["whole_bp"] / 100) if c.get("whole_bp") else "-",' '                "-",' "v5: memo without the whole-name score (R4-m2)"
p match.py '        if c.get("kind") == "entity":
            return "Strong match: the whole name and the country agree (a company has no date of birth)."' '' "v5: entity strong note worded as for a person (R4-I1)"
echo "caught $caught of $total"
