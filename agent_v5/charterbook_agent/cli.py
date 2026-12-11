"""Charterbook screening agent.

  python3 -m charterbook_agent download --out /opt/charterbook/agent/lists
  python3 -m charterbook_agent screen --lists DIR --subjects FILE --out DIR [--demo-list FILE] [--ai-key-file FILE]
  python3 -m charterbook_agent verify MEMO.json
  python3 -m charterbook_agent record --out FILE --role "compliance officer" --text "..."
  python3 -m charterbook_agent post --run DIR --fund PKGPATH --master ADDR [--dry-run]

The agent recommends; the compliance officer decides. Its on-chain key is a
session key of the officer, limited by the chain to the fund realm, and the
fund refuses every decision from it.
"""
import argparse
import json
import os
import re
import subprocess
import sys
import time

from . import download, match, memo, parse, sources


def load_lists(lists_dir, demo_list=None):
    """Loads the files of a `download` folder, checking each against the
    SHA-256 and the entry floor recorded at download. A folder of test
    fixtures says so in its manifest; its lists are never posted on chain."""
    with open(os.path.join(lists_dir, "manifest.json")) as f:
        manifest = json.load(f)
    fixture = bool(manifest.get("test_fixture"))
    entries, used = [], []
    for l in manifest["lists"]:
        path = os.path.join(lists_dir, l["file"])
        if download.sha256_file(path) != l["sha256"]:
            raise SystemExit("list file changed since download: " + path)
        _, es = parse.parse(l["code"], sources.by_code(l["code"])["parser"], path)
        if not fixture:
            try:
                download.check_count(l["code"], len(es), es)
            except RuntimeError as e:
                raise SystemExit(str(e))
        entries += es
        used.append({k: l[k] for k in ("code", "name", "source", "published", "sha256")})
        used[-1]["names"] = sum(len(e.names) for e in es)
    if demo_list:
        _, es = parse.parse_uk(demo_list)
        for e in es:
            e.list = "DEMO"
        entries += es
        used.append({"code": "DEMO", "name": "Synthetic test entries (not a real list; never posted on chain)",
                     "source": os.path.basename(demo_list), "published": "", "sha256": download.sha256_file(demo_list),
                     "names": sum(len(e.names) for e in es)})
    return entries, used, fixture


def cmd_screen(a):
    entries, used, fixture = load_lists(a.lists, a.demo_list)
    ix = match.Index(entries)
    with open(a.subjects) as f:
        subjects = json.load(f)
    ids = [s.get("id", "") for s in subjects]
    if len(set(ids)) != len(ids) or not all(re.fullmatch(r"[A-Za-z0-9_-]{1,40}", i) for i in ids):
        raise SystemExit("each subject needs a unique id of letters, digits, - or _")
    os.makedirs(a.out, mode=0o700, exist_ok=False)
    summary = {"lists": [l for l in used if l["code"] != "DEMO"], "test_fixture": fixture,
               "subjects": [], "batches": {}}
    counts = {}
    for s in subjects:
        if ("wallet" in s) == ("sub_account" in s):
            raise SystemExit(s["id"] + ": give either a wallet or a sub_account")
        rec, cands, problems = ix.screen(s)
        counts[rec] = counts.get(rec, 0) + 1
        m = {
            "version": 5,
            "subject": {k: s[k] for k in ("id", "wallet", "sub_account", "period", "name", "dob", "nationality", "kind", "source_addresses") if k in s},
            "lists": used,
            "thresholds": {"refer_bp": match.bp(match.REFER), "strong_bp": match.bp(match.STRONG)},
            "screened_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
            "recommendation": rec,
            "input_problems": problems,
            "candidates": cands,
        }
        if a.ai_key_file:
            try:
                m["narrative"] = memo.ai_narrative(m, a.ai_key_file)
            except Exception as e:  # the memo stands without it
                m["narrative_error"] = type(e).__name__
        salt, c = memo.commit(m)
        rec_file = {"memo": m, "salt": salt, "commitment": c}
        base = os.path.join(a.out, s["id"])
        for ext, body in ((".json", json.dumps(rec_file, indent=2, ensure_ascii=False)), (".md", memo.markdown(rec_file))):
            fd = os.open(base + ext, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            with os.fdopen(fd, "w") as f:
                f.write(body)
        entry = {"id": s["id"], "commitment": c}
        if "wallet" in s:
            entry["wallet"] = s["wallet"]
        else:
            entry["sub_account"] = s["sub_account"]
            entry["period"] = int(s["period"])
            summary["batches"].setdefault(str(int(s["period"])), []).append(c)
        summary["subjects"].append(entry)
        # The log shows no outcome next to a commitment (review m9): outcomes stay in the memos.
        print("%-12s screened  commitment %s" % (s["id"], c))
    for p, cs in list(summary["batches"].items()):
        batch = {"period": int(p), "subjects": sorted(cs), "lists": summary["lists"]}
        salt, c = memo.commit(batch)
        summary["batches"][p] = {"batch": batch, "salt": salt, "commitment": c}
        print("batch for period %s: %d sub-account(s)  commitment %s" % (p, len(cs), c))
    print("screened %d: %s (outcomes in the memos, mode 600)" % (
        len(subjects), ", ".join("%d %s" % (n, r) for r, n in sorted(counts.items()))))
    fd = os.open(os.path.join(a.out, "summary.json"), os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w") as f:
        json.dump(summary, f, indent=2)


def cmd_verify(a):
    with open(a.memo) as f:
        r = json.load(f)
    if "memo" not in r and "batch" in r:
        r = {"memo": r["batch"], "salt": r["salt"], "commitment": r["commitment"]}
    ok = memo.verify(r)
    print("commitment %s: %s" % (r["commitment"], "OK" if ok else "DOES NOT MATCH"))
    sys.exit(0 if ok else 1)


def cmd_record(a):
    """A salted record for a decision taken by a person (the officer, the
    administrator): the same scheme as the agent's memos, so `verify` checks it."""
    m = {"version": 2, "role": a.role, "record": a.text,
         "recorded_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}
    salt, c = memo.commit(m)
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), mode=0o700, exist_ok=True)
    fd = os.open(a.out, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w") as f:
        json.dump({"memo": m, "salt": salt, "commitment": c}, f, indent=2, ensure_ascii=False)
    print(c)


SHOW = ("OK!", "GAS USED", "STORAGE DELTA", "TOTAL TX COST")
SHOW_IN = ("panic:", "error", "Error", "not permitted", "insufficient")


def _gnokey(a, pkg, func, args):
    """Returns (ok, output). In a dry run, prints the call and returns ok."""
    cmd = [a.gnokey, "maketx", "call", "-home", a.home, "-insecure-password-stdin", "-master", a.master,
           "-pkgpath", pkg, "-func", func]
    for x in args:
        cmd += ["-args", str(x)]
    cmd += ["-gas-fee", "%dugnot" % (a.gas // 500), "-gas-wanted", str(a.gas), "-chainid", a.chain,
            "-remote", a.remote, "-broadcast", a.key]
    print("CALL %s %s %s" % (pkg, func, " ".join(map(str, args))))
    if a.dry_run:
        return True, ""
    with open(a.pass_file, "rb") as pw:
        r = subprocess.run(cmd, stdin=pw, capture_output=True, text=True)
    out = r.stdout + r.stderr
    for line in out.splitlines():
        if line.startswith(SHOW) or any(k in line for k in SHOW_IN):
            print("   " + line.strip()[:300])
    return "OK!" in out, out


def cmd_post(a):
    """Posts the list fingerprints, the wallet recommendations and the batch
    commitments. Each call that lands is written to posted.txt in the run
    folder and is not sent again when post runs again (agent review 2, I6)."""
    with open(os.path.join(a.run, "summary.json")) as f:
        summary = json.load(f)
    if summary.get("test_fixture") and not a.dry_run:
        raise SystemExit("these screenings used test fixtures: nothing is posted on chain")
    log = os.path.join(a.run, "posted.txt")
    done = set()
    if os.path.exists(log):
        with open(log) as f:
            done = {line.rstrip("\n") for line in f if line.strip()}
    calls = [(a.fund, "PostListSnapshot", [l["code"], l["published"], l["sha256"]], "snapshot already recorded")
             for l in summary["lists"]]
    calls += [(a.fund, "RecommendWallet", [s["wallet"], s["commitment"]], None)
              for s in summary["subjects"] if "wallet" in s]
    calls += [(a.fund + "/nominee", "RecommendBatch", [p, b["commitment"]], None)
              for p, b in sorted(summary["batches"].items())]
    fails = 0
    for pkg, func, args, already in calls:
        key = " ".join([func] + [str(x) for x in args])
        if key in done:
            print("SKIP %s (posted before)" % key[:120])
            continue
        ok, out = _gnokey(a, pkg, func, args)
        if ok or (already and already in out):
            if not a.dry_run:
                fd = os.open(log, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
                with os.fdopen(fd, "a") as f:
                    f.write(key + "\n")
        else:
            fails += 1
    print("failures: %d" % fails)
    sys.exit(1 if fails else 0)


def main(argv=None):
    p = argparse.ArgumentParser(prog="charterbook_agent")
    sp = p.add_subparsers(dest="cmd", required=True)
    d = sp.add_parser("download")
    d.add_argument("--out", required=True)
    s = sp.add_parser("screen")
    s.add_argument("--lists", required=True)
    s.add_argument("--subjects", required=True)
    s.add_argument("--out", required=True)
    s.add_argument("--demo-list")
    s.add_argument("--ai-key-file")
    rc = sp.add_parser("record")
    rc.add_argument("--out", required=True)
    rc.add_argument("--role", required=True, choices=["compliance officer", "administrator"])
    rc.add_argument("--text", required=True)
    v = sp.add_parser("verify")
    v.add_argument("memo")
    po = sp.add_parser("post")
    po.add_argument("--run", required=True)
    po.add_argument("--fund", required=True, help="package path of the fund realm")
    po.add_argument("--master", required=True, help="the compliance officer's address")
    po.add_argument("--key", default="cb-agent")
    po.add_argument("--home", default="/opt/charterbook/keys/keyring")
    po.add_argument("--pass-file", default="/opt/charterbook/keys/cb-agent.pass")
    po.add_argument("--gnokey", default="/opt/gno-onyx/v1.8.0-rc.1/gnokey")
    po.add_argument("--remote", default="https://rpc.onyx.testnets.gno.land:443")
    po.add_argument("--chain", default="onyx-1")
    po.add_argument("--gas", type=int, default=30000000)
    po.add_argument("--dry-run", action="store_true")
    a = p.parse_args(argv)
    if a.cmd == "download":
        print(download.download_all(a.out))
    elif a.cmd == "screen":
        cmd_screen(a)
    elif a.cmd == "record":
        cmd_record(a)
    elif a.cmd == "verify":
        cmd_verify(a)
    elif a.cmd == "post":
        cmd_post(a)


if __name__ == "__main__":
    main()
