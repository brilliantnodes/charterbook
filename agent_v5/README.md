# Charterbook screening agent (v5)

Screens fund investors against the official public sanctions lists, writes an
off-chain memo for the compliance officer, and posts on chain only:

- each list file's fingerprint (`PostListSnapshot`: list code, publication date, SHA-256), and
- a salted commitment per screening (`RecommendWallet`; `RecommendBatch` for the nominee's sub-accounts).

It **recommends**. The compliance officer **decides** every case with her own key.
Its on-chain key is a session key of the officer, limited by the chain to the
fund realm; the fund refuses every decision signed with it.

## Lists (official sources only, downloaded before each run)

| Code | List | Source |
|---|---|---|
| UN | UN Security Council Consolidated List | scsanctions.un.org (XML) |
| AE-LTL | UAE Local Terrorist List | uaeiec.gov.ae, "Local Terrorist List" (PDF) |
| US-SDN | OFAC SDN List | OFAC Sanctions List Service (XML) |
| US-CONS | OFAC Consolidated (non-SDN) List | OFAC Sanctions List Service (XML) |
| EU-FSF | EU Financial Sanctions Files | webgate.ec.europa.eu (XML) |
| UK-SL | UK Sanctions List | FCDO (XML). The OFSI list closed on 28 Jan 2026 and is not used. |

No list data is kept in this repository. The UAE list is published only as a
PDF, a printed spreadsheet. Its date is the PDF's creation date. Each printed
row is read with its serial number and table ("table 2, row 14"), its kind (a
person or an organisation, from the row's category cell), its nationality (the
cell printed right after the category, in Arabic: a country or nationality word,
read even when the PDF's text reorders its letters; "-" or a word not in the
agent's table gives none; for an organisation it is its country), its names, its
family-name cell and, for a person, the date printed right after the names (the
date of birth; later dates are the identity document's, and an organisation's
dates are never read as a birth date). The printed dates are month/day/year in most
rows: the full date is kept only when the order is certain, otherwise the year.
Names come out without spaces, so they are matched on letters; an
organisation's name can keep broken spacing, which the letters route ignores.

Dates of birth are read as the lists give them: exact dates, years, ranges,
"circa" and "approximately" (widened by two years either side), a UN date given
only in a note (a year, or an age range counted back from the listing year), a
lone EU `yearRangeTo`. A UK "19yy" gives only a century and is read as no date.

## Matching

Names are normalised (accents, case, punctuation and typographic dashes and
quotes, titles, the article al/el/ul; ð, ħ, ə, ŋ, ɔ, ɛ, ɓ, ɗ, ƙ, ŧ and similar
letters folded to a-z; soft hyphens and zero-width characters dropped), joined
compounds are split ("Abdulrahman" is compared as "Abd Rahman", and the unsplit
words are tried too),
and common transliterations are folded to one form (Mohammed/Muhammad/Mohamad,
Ahmed/Ahmad, Hasan/Hassan, Hussein/Husain, Yusuf/Youssef, Omar/Umar, Abd/Abdul,
and others). Four routes, the highest score kept:

1. the whole name, words in any order (Levenshtein);
2. the whole name, letters only (spacing and hyphens do not matter);
3. word by word with the best pairing ("word by word"), for names with the same
   number of words, a shorter form of the other, or an initial: each word must reach 75%, or
   sound alike once vowels and doubled letters are ignored (never across two
   different name families, such as Hasan and Husain); the length-weighted
   average must reach 85%; a shorter form loses 3%, and a name with an initial
   on either side scores at most 90%;
4. the UAE list prints names without spaces: a given name and family name found
   in order in the printed name scores 88%; with another spelling of the same
   name family, or one letter changed in either name, 86%.

Benchmark: the UAE Central Bank's May 2026 review used 90% (UAE list) and 95%
(UN list). Ours:

- **refer** at 85% or more;
- **strong** (recommend *not eligible: restrict*) only when the whole name (the best of
  routes 1 and 2, kept on every candidate whatever route scored highest) scores 92% or
  more, the nationality does not differ, and one of:
  - the exact full date of birth agrees (neither date being 1 January);
  - a year agrees (a listed year, an approximate year or a range of at most 10 years that
    holds the investor's year; a 1 January date on either side counts as a year only, as
    it is a common placeholder) and the nationality agrees too;
  - the list gives no date of birth, or only a range of more than 10 years that holds
    the investor's year, and the nationality agrees.

  For a company (kind entity) there is no date to compare: the whole name and the
  country agreeing is strong. The investor gives the country of registration; the
  agent compares it with every country the list gives for the company: its listed
  nationality or registration, and the countries of its listed addresses (on 28 Nov
  2026, 13,468 of 17,024 listed entities have one).

  A declared source wallet that is an OFAC-listed digital-currency address is strong.
  Nothing else is strong;

  Some listed persons can never be strong, whatever the investor declares: on 28 Nov 2026,
  1,387 of 17,198 listed persons have neither an exact date of birth (other than 1 January)
  nor a listed nationality. With the whole name at 92% or more they are referred at high
  priority, never found eligible.
- **high priority** (referred, and always shown in the memo): the exact date of birth with
  only part of the name; and a whole name at 92% or more with a year that agrees but no
  nationality to match, a listed range of more than 10 years without the nationality, the
  same year but another day, the day and month swapped (a common keying error), a
  nationality that differs, or no date given;
- a date of birth that differs (no listed date or range holds the investor's year) is never strong;
- nationalities are compared by ISO 3166 code (an alias table that also reads the alpha-3
  codes printed on passports; "NA", "none" and the like mean not given, never Namibia; an
  unknown name gives "unknown");
- persons are compared with persons, entities (companies, ships) with entities; a subject
  without a kind is screened against both;
- input the agent cannot read or that is incomplete is **referred**, never found eligible:
  no Latin-script word, a letter that is not Latin script, a Latin letter it cannot fold to
  a-z, a missing or unknown kind, a person without a date of birth or a nationality, a
  nationality it does not recognise, a malformed, impossible, future or pre-1900 date,
  source addresses not given as a list.

Outcomes: *eligible* (no candidate, no input problem), *refer to the officer*, *not eligible: restrict*.

Candidates are sorted by evidence first (a listed wallet, a strong match, an exact date,
a year that agrees, a wide range, a near date, the nationality, the rest, a date that
differs), then by score. Each candidate shows its route's score and its whole-name
score, which decides "strong". The officer's markdown
memo always shows every candidate with a date that agrees or is near or a high priority,
then the next ones up to 50, and says how many it shows ("Showing 50 of 93"); the JSON
memo holds them all.

Each list must parse to at least a floor of entries (UN 800, AE-LTL 200, US-SDN 15,000,
US-CONS 300, EU-FSF 5,000, UK-SL 5,000) and of names with aliases (UN 2,600, AE-LTL 250,
US-SDN 31,000, US-CONS 1,150, EU-FSF 21,500, UK-SL 11,000: about 70% of the counts on
28 Nov 2026), and keep its known root element, or nothing is screened or posted: a
changed format can never be fingerprinted on chain as screened.

## Memo and commitment

`commitment = SHA-256(salt ‖ canonical JSON of the memo)`, with a fresh 32-byte
salt. Memos hold only strings, integers (scores in basis points) and lists, and
the JSON has sorted keys and no spaces, so it equals RFC 8785 (JCS) and can be
checked in any language. The memo lists the files used (with their SHA-256), the
thresholds, the input problems, the candidates and the recommendation. It stays
off chain (mode 600). Anyone given the memo (which holds its salt) can check it:

```
python3 -m charterbook_agent verify MEMO.json
```

Decisions taken by people (the officer's eligibility decisions, the
administrator's valuation references) are recorded the same way, and `verify`
checks them too:

```
python3 -m charterbook_agent record --out FILE --role "compliance officer" --text "..."
```

The run log shows each subject's commitment but never its outcome: outcomes stay in the memos.

An optional summary for the officer can be written by Claude
(`--ai-key-file`, the key read from a file on the server, never printed). It never
changes the recommendation. It sends the subject's name, date of birth,
nationality and the top three candidates to the Anthropic API: for real
investors this needs a data-processing agreement and the investor's notice. The
demo does not use it.

## Run

```
python3 -m charterbook_agent download --out /opt/charterbook/agent/lists
python3 -m charterbook_agent screen --lists /opt/charterbook/agent/lists/<stamp> --subjects subjects.json --out /opt/charterbook/agent/runs/<name>
python3 -m charterbook_agent post --run /opt/charterbook/agent/runs/<name> --fund <fund package path> --master <officer address>
```

`post` writes each call that landed to `posted.txt` in the run folder and does
not send it again when run again; a list snapshot the fund already holds counts
as posted.

Needs Python 3.10+ and, for the UAE list, `pdftotext`/`pdfinfo` (poppler-utils).

## Tests

```
python3 -m unittest discover -s tests -v
CB_REAL_LISTS=/opt/charterbook/agent/lists/<stamp> python3 -m unittest discover -s tests -v
```

Fixtures are synthetic (invented names, invented addresses). With `CB_REAL_LISTS`,
a test screens the demo's fictional investors against the real lists and
requires that none matches a real listed person, and that each list parses
above its floors. `scripts/mutate_agent_v4.sh` applies 124 deliberate breakages
(including those of the three agent reviews); each must make a test fail.

Demo cases use a separate synthetic list (`tests/fixtures/DEMO.xml`, labelled
DEMO, never posted on chain), so no real person is ever shown as a match. Screenings made with test fixtures are never posted on chain.
