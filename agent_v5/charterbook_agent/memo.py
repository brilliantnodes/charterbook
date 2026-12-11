"""The off-chain screening memo and its salted commitment.

Only the commitment goes on chain. The memo stays with the compliance
officer; anyone given the memo and its salt can check it against the chain.
"""
import hashlib
import json
import os
import secrets
import urllib.request

AI_MODEL_DEFAULT = "claude-sonnet-5-5"



# Rows of the markdown memo besides those always shown (review 2, I4).
MEMO_ROWS = 50

def canonical(obj):
    """Sorted keys, no spaces, UTF-8. Memos hold only strings, integers and
    lists (scores in basis points), so this equals RFC 8785 (JCS) for them and
    can be checked in any language."""
    _no_floats(obj)
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")


def _no_floats(o):
    if isinstance(o, float):
        raise TypeError("memos hold no floating-point numbers (use basis points)")
    if isinstance(o, dict):
        for v in o.values():
            _no_floats(v)
    elif isinstance(o, (list, tuple)):
        for v in o:
            _no_floats(v)


def commit(obj, salt_hex=None):
    salt_hex = salt_hex or secrets.token_hex(32)
    return salt_hex, hashlib.sha256(bytes.fromhex(salt_hex) + canonical(obj)).hexdigest()


def verify(record):
    """record: {"memo": ..., "salt": ..., "commitment": ...}"""
    return commit(record["memo"], record["salt"])[1] == record["commitment"]


def ai_narrative(memo, key_file, model=None):
    """Optional plain-language summary for the officer, written by Claude.
    It never changes the recommendation, which the matcher sets. The key is
    read from a file the operator placed on the server; it is never printed."""
    with open(key_file) as f:
        key = f.read().strip()
    subject = memo["subject"]
    prompt = (
        "You assist a fund's compliance officer. Summarise this sanctions screening result in at most "
        "120 words of plain English for the officer. State the recommendation as given, the number of "
        "candidate matches, and for each of the top three: list, score, and what the date of birth and "
        "nationality checks say. Do not decide, do not change the recommendation, do not speculate about "
        "the person. Data (JSON):\n" + json.dumps({
            "recommendation": memo["recommendation"],
            "subject": {k: subject.get(k) for k in ("name", "dob", "nationality", "kind")},
            "candidates": memo["candidates"][:3],
            "candidate_count": len(memo["candidates"]),
        }, ensure_ascii=False))
    req = urllib.request.Request(
        "https://api.anthropic.com/v1/messages",
        data=json.dumps({"model": model or os.environ.get("CB_AI_MODEL", AI_MODEL_DEFAULT),
                         "max_tokens": 400,
                         "messages": [{"role": "user", "content": prompt}]}).encode(),
        headers={"x-api-key": key, "anthropic-version": "2023-06-01", "content-type": "application/json"})
    with urllib.request.urlopen(req, timeout=60) as r:
        out = json.load(r)
    text = "".join(b.get("text", "") for b in out.get("content", []) if b.get("type") == "text").strip()
    return {"model": out.get("model", model), "text": text}


def markdown(record):
    m = record["memo"]
    s = m["subject"]
    who = s.get("wallet") or ("sub-account " + s.get("sub_account", ""))
    lines = [
        "# Screening memo: %s" % s.get("id", ""),
        "",
        "Confidential: for the compliance officer. The officer decides; this is a recommendation.",
        "",
        "| | |", "|---|---|",
        "| Subject | %s |" % s.get("name", ""),
        "| Account | `%s` |" % who,
        "| Date of birth / nationality | %s / %s |" % (s.get("dob") or "not given", s.get("nationality") or "not given"),
        "| Screened at (UTC) | %s |" % m["screened_at"],
        "| **Recommendation** | **%s** |" % m["recommendation"],
        "| Input problems | %s |" % ("; ".join(m.get("input_problems", [])) or "none"),
        "| Commitment posted on chain | `%s` |" % record["commitment"],
        "",
        "## Lists used",
        "",
        "| Code | List | Published | SHA-256 of the official file | Names |",
        "|---|---|---|---|---:|",
    ]
    for l in m["lists"]:
        lines.append("| %s | %s | %s | `%s` | %d |" % (l["code"], l["name"], l["published"], l["sha256"], l["names"]))
    lines += ["", "## Candidates (%d)" % len(m["candidates"]), ""]
    if not m["candidates"]:
        lines.append("None at or above the referral threshold of %.0f%%." % (m["thresholds"]["refer_bp"] / 100))
    else:
        cands = m["candidates"]
        # Every candidate with evidence beyond the name (a listed wallet, a
        # date that agrees or is near, a high priority) is always shown; the
        # rest up to 50 in all (review 2, I4). Candidates are already sorted
        # by evidence, then score.
        shown = [c for c in cands if c.get("priority") == "high" or c["dob"] in ("exact", "match", "wide range", "same year", "day and month swapped") or c["route"].startswith("source of funds")]
        for c in cands:
            if len(shown) >= MEMO_ROWS:
                break
            if c not in shown:
                shown.append(c)
        shown.sort(key=cands.index)
        if len(shown) < len(cands):
            lines += ["Showing %d of %d candidates: every candidate with a date that agrees or is near, or a high priority, then the next by evidence and score. The full list is in the JSON memo." % (len(shown), len(cands)), ""]
        # The whole-name score decides "strong", whatever route scored
        # highest, so it is shown beside the route's score (agent review 4, m2).
        lines += ["| Priority | List | Reference | Listed name | Score | Whole name | Route | Date of birth | Nationality | Note |",
                  "|---|---|---|---|---:|---:|---|---|---|---|"]
        for c in shown:
            lines.append("| %s | %s | %s | %s | %.2f%% | %s | %s | %s | %s | %s |" % (
                c.get("priority", ""), c["list"], c["ref"], c["listed_name"], c["score_bp"] / 100,
                "%.2f%%" % (c["whole_bp"] / 100) if c.get("whole_bp") else "-",
                c["route"], c["dob"], c["nationality"], c["note"]))
    if m.get("narrative"):
        lines += ["", "## Summary by %s" % m["narrative"]["model"], "", m["narrative"]["text"]]
    lines += ["", "To check: SHA-256(salt bytes ‖ canonical JSON of the memo) equals the commitment. Salt: `%s`." % record["salt"], ""]
    return "\n".join(lines)
