#!/usr/bin/env python3
"""chain_check_v3.py - compare every .gno file of a deployed Charterbook fund with a local source tree.
v3 = v2 naming the tree it compares with in its summary line.
Usage: python3 tools/chain_check_v3.py <deployer address> <name> [src dir]
Reads each file over RPC (vm/qfile), maps the local import paths (cbtest/charterbook ->
<deployer>/<name>) and reports identical or different, with the bundle's file count."""
import base64, json, os, sys, urllib.parse, urllib.request
RPC = "https://rpc.onyx.testnets.gno.land"
dep, name = sys.argv[1], sys.argv[2]
src = sys.argv[3] if len(sys.argv) > 3 else os.path.join(os.path.dirname(__file__), "..", "src_v14")
pk = {"fundmath": f"gno.land/p/{dep}/{name}/fundmath", "tusd": f"gno.land/r/{dep}/{name}/tusd",
      "fund": f"gno.land/r/{dep}/{name}/fund", "nominee": f"gno.land/r/{dep}/{name}/fund/nominee"}
def qfile(path):
    u = RPC + "/abci_query?path=" + urllib.parse.quote('"vm/qfile"') + "&data=" + urllib.parse.quote(base64.b64encode(path.encode()).decode())
    r = json.load(urllib.request.urlopen(u, timeout=30))["result"]["response"]["ResponseBase"]
    if r["Error"]: raise SystemExit("RPC error for " + path + ": " + json.dumps(r["Error"]))
    return base64.b64decode(r["Data"]).decode()
same = diff = 0
for d, p in pk.items():
    names = sorted(n for n in qfile(p).split("\n") if n.endswith(".gno"))
    local = sorted(n for n in os.listdir(os.path.join(src, d)) if n.endswith(".gno") and not n.endswith("_test.gno"))
    if names != local: print(f"{p}: file list differs: chain {names} local {local}"); diff += 1; continue
    for n in names:
        want = open(os.path.join(src, d, n)).read().replace("cbtest/charterbook", f"{dep}/{name}").rstrip("\n")
        got = qfile(p + "/" + n).rstrip("\n")
        ok = got == want; same += ok; diff += (not ok)
        print(f"{'identical' if ok else 'DIFFERENT'}  {p}/{n}")
print(f"\n{same} files identical to {os.path.basename(os.path.normpath(src))} (import paths mapped to {dep}/{name}), {diff} different")
sys.exit(1 if diff else 0)
