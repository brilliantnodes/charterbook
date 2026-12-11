#!/usr/bin/env bash
# charterbook_live_demo_v10.sh - Charterbook v15 on Onyx, step 2 (the server, as root): the scripted demo.
# v10 = v9 for the v15 fund (.../charterbook15/, /opt/charterbook/keys/live_fund_v15_charterbook15.env); the steps
# are unchanged.
# v9 = v8 with the agent's subscription screenings numbered E.21-E.22 (in v8 they took E.19-E.20,
# the numbers of the settlement step of period 1, which was then skipped). Use v9, not v8.
# v8 = v7 for the v14 fund (memorandum v14.0), with the v14 steps:
#   - investors ask on-chain to be screened (RequestEligibility) before the agent screens them;
#   - the fund refuses the officer's decision on a wallet the agent has not screened (C.3), and the
#     nominee realm is decided with a recorded reason (DecideWalletUnscreened, nominee-realm);
#   - H: replacing a role holder's key: the manager proposes a new auditor key, the fund refuses his own
#     approval and the auditor's, the reviewer approves, and the change waits out one day's notice;
#     run the script again a day later and H.6 completes it;
#   - every transaction hash is kept in the log (TX HASH lines), for the evidence file.
# Runs after charterbook_live_deploy_v10.sh (CB_NAME=charterbook15), against the fund in
# /opt/charterbook/keys/live_fund_v15_charterbook15.env.
#   0. no chain effect: installs the screening agent v5, downloads the six official lists, runs the
#      agent's tests, screens four fictional investors;  A. set-up and launch;  B. the agent's session
#      key;  C. the agent posts list fingerprints and its commitments;  D. the officer decides;
#   E. period 1 (the agent also screens each subscription's source of funds, E.21-E.22);  F. period 2;
#   H. a role key replaced;  G. pages.
# Resume after a failure: run the same command again. Every chain step is numbered (A.1, A.2, ...);
# a step that succeeded is written to /opt/charterbook/agent/live_steps_v10_<fund>.env and skipped on the next run, with
# the numbers it returned (subscription, payment and NAV proposal numbers). The script stops at the
# first failed step (agent review 2, I6). If a step landed on chain but its answer was lost (check the
# fund's trail), mark it done and go on: SKIP=<step> /opt/charterbook/keys/charterbook_live_demo_v10.sh
# and, for a step that returns a number (E.6, E.7, F.1, a NAV proposal), give the number the trail
# shows: SKIP=E.6 SET=SUB1:3 /opt/charterbook/keys/charterbook_live_demo_v10.sh
# Testnet only; fictional fund and people.
set -uo pipefail
G=/opt/gno-onyx/v1.8.0-rc.1/gnokey
GSHA=cd66b953213e3f7a1c8d62282769aa94bddc6cceb98ddf35c87e3d5e398b57b2
K=/opt/charterbook/keys
A=/opt/charterbook/agent
REMOTE=https://rpc.onyx.testnets.gno.land:443
CHAIN=onyx-1
AGENT_SHA=801e738e1f1f2adaadba9ee8773e79d47a69f3ebad476eb11eb27cd96b154acb
FUND_BUNDLE=f22dc908898aad1a72b4e5f525211f55037a73ea23e336afd84d4547de5c67fc  # the v15 bundle of charterbook_live_deploy_v10.sh
STAMP=$(date -u +%Y%m%d_%H%M%S)
FUNDENV="$K/live_fund_v15_charterbook15.env"
SKIP=${SKIP:-}
if [ -n "$SKIP" ] && ! [[ "$SKIP" =~ ^[A-H]\.[0-9]{1,2}$ ]]; then echo "STOP: SKIP must be a step number such as E.7"; exit 1; fi
SET=${SET:-}
if [ -n "$SET" ] && ! [[ "$SET" =~ ^(SUB1|SUB2|OUT1|NAV_E|NAV_F|ROLE1):[0-9]{1,6}$ ]]; then echo "STOP: SET must be SUB1, SUB2, OUT1, NAV_E or NAV_F, a colon and a number"; exit 1; fi
mkdir -p "$A" && chmod 700 "$A"
exec > >(tee -a "$K/live_demo_$STAMP.log") 2>&1
echo "$GSHA  $G" | sha256sum -c - >/dev/null || { echo "gnokey checksum MISMATCH"; exit 1; }
R=$(sed -n 's/^R=//p' "$FUNDENV" 2>/dev/null | head -1)
[ -n "$R" ] || { echo "STOP: $FUNDENV is missing: run charterbook_live_deploy_v10.sh first (it writes the file only after a complete deployment)"; exit 1; }
[ "$(sed -n 's/^BUNDLE=//p' "$FUNDENV" | head -1)" = "$FUND_BUNDLE" ] || { echo "STOP: $FUNDENV is not for the v15 bundle of the deploy v10 (agent review 4, m5)"; exit 1; }
[[ "$R" =~ ^gno\.land/r/g1[0-9a-z]+/[a-z][a-z0-9_]{2,30}$ ]] || { echo "STOP: $FUNDENV names an odd path: $R"; exit 1; }
FID=$(printf '%s' "$R" | sha256sum | cut -c1-12)
STATE="$A/live_state_v10_$FID.env"
STEPS="$A/live_steps_v10_$FID.env"
AD() { grep "^$1 " "$K/live_addresses.txt" | cut -d' ' -f2; }
DEP=$(AD cb-deployer); MGR=$(AD cb-mgr); ADM=$(AD cb-admin); REV=$(AD cb-rev); OFF=$(AD cb-off); AUD=$(AD cb-aud)
BANK=$(AD cb-bank); CPTY=$(AD cb-cpty); OP=$(AD cb-op); INV1=$(AD cb-inv1); INV2=$(AD cb-inv2); INV3=$(AD cb-inv3)
INV4=$(AD cb-inv4); AGENT=$(AD cb-agent-live); AUD2=$(AD cb-aud2)
for v in DEP MGR ADM REV OFF AUD AUD2 BANK CPTY OP INV1 INV2 INV3 INV4 AGENT; do
  [ -n "${!v}" ] || { echo "STOP: no address for $v in $K/live_addresses.txt"; exit 1; }
done
SUB=$(printf 'Charterbook demo sub-account 1' | sha256sum | cut -d' ' -f1)
FAILS=0
SHOW='^\(|OK!|TX HASH|HEIGHT|GAS USED|STORAGE DELTA|TOTAL TX COST|panic:|[Ee]rror|not permitted|insufficient'

q() { "$G" query vm/qeval -data "$1" -remote "$REMOTE" 2>&1; }
call() { # key pkg func [gas] -- args...
  local key=$1 pkg=$2 fn=$3 gas=50000000; shift 3
  if [ "${1:-}" != "--" ] && [ -n "${1:-}" ]; then gas=$1; shift; fi
  [ "${1:-}" = "--" ] && shift
  local a=(); for x in "$@"; do a+=(-args "$x"); done
  echo; echo "### $key  $pkg.$fn $*"
  LAST=$(cat "$K/$key.pass" | "$G" maketx call -home "$K/keyring" -insecure-password-stdin -pkgpath "$R$pkg" -func "$fn" "${a[@]}" \
    -gas-fee $((gas / 500))ugnot -gas-wanted "$gas" -chainid "$CHAIN" -remote "$REMOTE" -broadcast "$key" 2>&1)
  grep -E "$SHOW" <<<"$LAST" | grep -v '^ *[0-9]* */' | head -8
  if ! grep -q "OK!" <<<"$LAST"; then
    [ -n "${EXPECTING:-}" ] || echo "!! FAILED"
    FAILS=$((FAILS + 1))
  fi
}
expect_fail() { # "expected panic text" key pkg func args...
  local want=$1; shift
  local before=$FAILS; EXPECTING=1 call "$@"
  if [ $FAILS -gt $before ] && grep -qF "$want" <<<"$LAST"; then FAILS=$before; echo "(refused, as expected: $want)"
  elif [ $FAILS -gt $before ]; then echo "!! REFUSED FOR ANOTHER REASON (expected: $want)"
  else echo "!! SHOULD HAVE BEEN REFUSED: $want"; FAILS=$((FAILS + 1)); fi
}
call_or_done() { # "refusal that means it is done already" key pkg func args...: for a call whose
  # earlier attempt may have landed with its answer lost (agent review 2, I6)
  local already=$1; shift
  local before=$FAILS
  call "$@"
  if [ $FAILS -gt $before ] && grep -qF "$already" <<<"$LAST"; then FAILS=$before; echo "(done already: $already)"; fi
}
decided_at() { # wallet -> the expiry of its eligibility decision (0 when never decided), or nothing
  answer "$R/fund.WalletStatus(\"$1\")" | sed -nE 's/.*\(([0-9]+) int64\).*/\1/p' | head -1
}
decide() { # wallet true|false record-id text: skipped when the wallet was decided already (an answer lost)
  local d; d=$(decided_at "$1")
  [ -n "$d" ] || { FAILS=$((FAILS + 1)); return; }
  if [ "$d" != "0" ]; then echo "$1 was decided already: no second decision"; return; fi
  call cb-off /fund DecideWallet -- "$1" "$2" 365 "$(record officer "$3" "compliance officer" "$4")"
}
deposit_once() { # amount: skipped when the nominee already holds it (an earlier answer lost)
  local b; b=$(answer "$R/fund/nominee.Balance()" | sed -nE 's/.*\(([0-9]+) int64\).*/\1/p' | head -1)
  [ -n "$b" ] || { FAILS=$((FAILS + 1)); return; }
  if [ "$b" -ge "$1" ]; then echo "the nominee already holds $b micro-tUSD: no second deposit"; return; fi
  call cb-inv4 /fund/nominee Deposit -- 1
}
attest_once() { # period commitment-text: skipped when the nominee page already shows that period's attestation
  local pg; pg=$("$G" query vm/qrender -data "$R/fund/nominee:" -remote "$REMOTE" 2>&1)
  grep -q '^data: ' <<<"$pg" || { echo "!! no answer from the nominee page"; FAILS=$((FAILS + 1)); return; }
  # The nominee page prints each attestation as "| period | `commitment` | yes | height |" (agent review 4, I2).
  if grep -qE "^\| $1 \| \`[0-9a-f]{64}\` \|" <<<"$pg"; then echo "period $1 is attested already: no second attestation"; return; fi
  call cb-off /fund/nominee AttestBatch -- "$1" "$(record officer "batch-$1" "compliance officer" "$2")"
}
fmt_amt() { # micro-units -> as the fund prints them: 1,234,567.000001 (agent review 4, m6)
  python3 -c 'import sys; a = int(sys.argv[1]); print("{:,}.{:06d}".format(a // 10**6, a % 10**6))' "$1"
}
outflow_once() { # instrument amount -> keeps the number of this period's open payment, or proposes one
  local dk id; dk=$("$G" query vm/qrender -data "$R/fund:desk" -remote "$REMOTE" 2>&1)
  grep -q '^data: ' <<<"$dk" || { echo "!! no answer from the desk"; FAILS=$((FAILS + 1)); return; }
  local amt; amt=$(fmt_amt "$2")
  id=$(sed -nE "s/^\| payment \| ([0-9]+) \| $1 \| $amt \|.*/\1/p" <<<"$dk" | head -1)
  if [ -n "$id" ]; then echo "payment #$id is already proposed: kept"; LAST="($id int64)"; return; fi
  call cb-mgr /fund ProposeOutflow -- "$1" "$2"
}
page() { echo; echo "== page $1"; "$G" query vm/qrender -data "$1" -remote "$REMOTE" 2>&1 | sed '1d; 2s/^data: //' | head -${2:-40}; }
period() { answer "$R/fund.CurrentPeriod()" | sed -nE 's/.*\(([0-9]+) int64\).*/\1/p' | head -1; }
settle() { # repeat Settle until the period is settled
  for i in 1 2 3 4 5; do
    call cb-cpty /fund Settle 400000000 -- 100
    grep -q "period settled" <<<"$LAST" && return
    grep -q "OK!" <<<"$LAST" || return
    sleep 6
  done
}
agent() { (cd "$AGD" && python3 -m charterbook_agent "$@"); }
record() { # folder id role text -> prints the commitment; the salted record stays on this server
  agent record --out "$A/$1/live_$STAMP/$2.json" --role "$3" --text "$4"
}
# ---- numbered steps (agent review 2, I6) ----
step_done() { grep -qx "STEP=$1" "$STEPS" 2>/dev/null; }
mark() { echo "STEP=$1" >> "$STEPS"; chmod 600 "$STEPS"; }
save() { echo "VAL_$1=$2" >> "$STEPS"; }
val() { sed -n "s/^VAL_$1=//p" "$STEPS" 2>/dev/null | tail -1; }
num() { sed -nE 's/^\(([0-9]+) int64\).*/\1/p' <<<"$LAST" | head -1; }
RAN=0
s() { # step-id command... : runs the command once; stops the script if it fails. A single
  # argument is a command line evaluated only when the step runs (so a skipped step writes no record).
  local id=$1; shift
  RAN=0
  if step_done "$id"; then echo "[step $id: done before, skipped]"; return 0; fi
  echo; echo "[step $id]"
  local before=$FAILS
  if [ $# -eq 1 ]; then eval "$1"; else "$@"; fi
  RAN=1
  if [ $FAILS -eq $before ]; then mark "$id"
  else echo "STOP at step $id. Nothing after it was sent. Fix the cause and run the same command again (steps done are skipped)."; exit 1; fi
}
s_num() { # step-id name command... : as s, and keeps the number the call returned
  local id=$1 name=$2; shift 2
  s "$id" "$@"
  if [ "$RAN" = 1 ]; then
    local n; n=$(num)
    [ -n "$n" ] || { echo "STOP at step $id: no number in the answer"; sed -i "/^STEP=$id\$/d" "$STEPS"; exit 1; }
    save "$name" "$n"
  fi
  [ -n "$(val "$name")" ] || { echo "STOP: step $id is marked done but its number $name was not kept; check the trail and SKIP"; exit 1; }
}
answer() { # a query whose answer is needed: stops the step when the chain gives none (agent review 3, m3)
  local out; out=$(q "$1")
  grep -q '^data: ' <<<"$out" || { echo "!! no answer to $1"; return 1; }
  printf '%s\n' "$out"
}
tusd_bal() { answer "$R/tusd.BalanceOf(\"$1\")" | sed -nE 's/.*\(([0-9]+) int64\).*/\1/p' | head -1; }
faucet() { # key address need: only when the wallet holds less than it needs (the faucet has a cooldown)
  local b; b=$(tusd_bal "$2")
  [ -n "$b" ] || { FAILS=$((FAILS + 1)); return; }
  if [ "$b" -ge "$3" ]; then echo "$1 already holds ${b} micro-tUSD: no faucet call"; return; fi
  call "$1" /tusd Faucet
}
is_open() { # 1 when the period is open, 0 when not, nothing when the chain gives no answer (agent review 4, m4)
  local out; out=$(answer "$R/fund.CurrentPeriod()") || return
  grep -c "(true bool)" <<<"$out"
}
cut_off() { # period: only if that period is still open
  local p o; p=$(period); o=$(is_open)
  if [ -z "$p" ] || [ -z "$o" ]; then echo "!! no answer to CurrentPeriod: nothing sent"; FAILS=$((FAILS + 1)); return; fi
  if [ "$p" = "$1" ] && [ "$o" = "0" ]; then echo "period $1 already cut off"; return; fi
  call cb-admin /fund CutOff
  sleep 6
}
settle_to() { # period: Settle, in batches of 10 (review 7, m3), until the next period has started
  local p
  for i in $(seq 1 40); do
    p=$(period)
    [ -n "$p" ] || { echo "!! no answer to CurrentPeriod: nothing sent"; FAILS=$((FAILS + 1)); return; }
    [ "$p" -gt "$1" ] && { echo "period $1 settled"; return; }
    call cb-cpty /fund Settle 400000000 -- 10
    grep -q "period settled" <<<"$LAST" && return
    grep -q "OK!" <<<"$LAST" || return
    sleep 6
  done
  [ "$(period)" -gt "$1" ] 2>/dev/null || { echo "!! the period is not settled after 40 batches"; FAILS=$((FAILS + 1)); }
}
cycle() { # section first-step-number NOTE-X-mark: cut-off, NAV with two keys (by its number), settlement
  local sec=$1 n=$2 mark=$3 p
  if step_done "$sec.$n"; then p=$(val "PERIOD_$sec"); else p=$(period); fi
  # An empty period is never kept (agent review 4, m4).
  [ -n "$p" ] || { echo "STOP at step $sec.$n: no answer to CurrentPeriod. Nothing was sent; run again."; exit 1; }
  step_done "$sec.$n" || [ "$(val "PERIOD_$sec")" = "$p" ] || save "PERIOD_$sec" "$p"
  s "$sec.$n" cut_off "$p"
  s_num "$sec.$((n + 1))" "NAV_$sec" 'call cb-admin /fund ProposeNAV -- "NOTE-X=$mark" "$(record administrator nav_p$p administrator "valuation file: NOTE-X=$mark tUSD micro-units")"'
  s "$sec.$((n + 2))" call_or_done "not allowed in state Settling" cb-rev /fund ApproveNAV -- "$(val "NAV_$sec")" false
  s "$sec.$((n + 3))" settle_to "$p"
}

# The code at R must be the deployed bundle, file by file (agent review 3, I3).
check_code() {
  local n=0 bad=0 line p want got
  while read -r line; do
    p=${line%% *}; want=${line##* }
    got=$("$G" query vm/qfile -data "$p" -remote "$REMOTE" 2>&1)
    if ! grep -q '^data: ' <<<"$got"; then echo "STOP: could not read $p from the chain; nothing was sent. Run again."; exit 1; fi
    got=$(sed '1d; 2s/^data: //' <<<"$got" | { c=$(cat); printf '%s' "$c"; } | sha256sum | cut -d' ' -f1)
    n=$((n + 1))
    [ "$got" = "$want" ] || { echo "!! $p on chain is not the deployed file"; bad=$((bad + 1)); }
  done < <(sed -n 's/^FILE=//p' "$FUNDENV")
  [ $n -ge 20 ] || { echo "STOP: $FUNDENV lists $n files, expected 20"; exit 1; }
  [ $bad -eq 0 ] || { echo "STOP: the code at $R is not the deployed v15 bundle ($bad file(s) differ); nothing was sent"; exit 1; }
  echo "code at $R checked: $n files, the deployed bundle $(sed -n 's/^BUNDLE=//p' "$FUNDENV" | cut -c1-12)"
}
check_code
NOM=$(q "$R/fund/nominee.Address()" | sed -nE 's/.*"(g1[0-9a-z]+)".*/\1/p' | head -1)
FUND=$(q "$R/fund.Address()" | sed -nE 's/.*"(g1[0-9a-z]+)".*/\1/p' | head -1)
[ -n "$FUND" ] && [ -n "$NOM" ] || { echo "STOP: the fund or the nominee is not on chain at $R"; exit 1; }
echo "fund $R/fund ($FUND); nominee $NOM"
LAUNCHED=$(q "$R/fund.Launched()" | grep -c "(true bool)")
if [ -n "$SKIP" ]; then
  step_done "$SKIP" && { echo "step $SKIP is already marked done"; } || { mark "$SKIP"; echo "step $SKIP marked done by hand (SKIP); going on"; }
fi
if [ -n "$SET" ]; then save "${SET%%:*}" "${SET#*:}"; echo "number ${SET%%:*} set by hand to ${SET#*:}"; fi
if [ "$LAUNCHED" -gt 0 ] && ! step_done A.9 && step_done A.8; then
  mark A.9; echo "the fund is launched: step A.9 landed, its answer was lost; marked done"
fi
if [ "$LAUNCHED" -gt 0 ] && ! step_done A.9; then
  echo "STOP: the fund is launched but this server has no record of the launch step: it was not launched by this script's run. Check $R/fund on the explorer."
  exit 1
fi

if ! [ -f "$STATE" ]; then
  echo; echo "======== 0. the screening agent (no chain effect)"
  D="$A/agent_v5_$STAMP"; mkdir -p "$D"
  base64 -d > "$D/bundle.tgz" <<'B64'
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
B64
  echo "$AGENT_SHA  $D/bundle.tgz" | sha256sum -c - || { echo "STOP: agent bundle checksum MISMATCH"; exit 1; }
  tar -xzf "$D/bundle.tgz" -C "$D" || exit 1
  AGD="$D/agent_v5"
  LISTS=$(agent download --out "$A/lists" | tail -1)
  [ -f "$LISTS/manifest.json" ] || { echo "STOP: list download failed (nothing on chain has changed; run again)"; exit 1; }
  (cd "$AGD" && CB_REAL_LISTS="$LISTS" python3 -m unittest discover -s tests 2>&1 | grep -E "^Ran |^OK|^FAILED")
  (cd "$AGD" && CB_REAL_LISTS="$LISTS" python3 -m unittest discover -s tests >/dev/null 2>&1) || { echo "STOP: agent tests failed"; exit 1; }
  cat > "$A/subjects_live_$STAMP.json" <<J
[
  {"id": "inv-clean", "wallet": "$INV1", "name": "Tomas Varga Lindqvist", "dob": "1979-11-20", "nationality": "Sweden", "kind": "person"},
  {"id": "inv-near", "wallet": "$INV2", "name": "Ilaria Penhallow", "dob": "1984-03-02", "nationality": "Greece", "kind": "person"},
  {"id": "inv-listed", "wallet": "$INV3", "name": "Zorvan Kestrelmoor", "dob": "1971-04-09", "nationality": "Cyprus", "kind": "person"},
  {"id": "sub-clean", "sub_account": "$SUB", "period": 1, "name": "Amara Okonkwo-Reyes", "dob": "1990-06-14", "nationality": "Nigeria", "kind": "person"}
]
J
  RUN="$A/runs/live_$STAMP"; mkdir -p "$A/runs"
  agent screen --lists "$LISTS" --subjects "$A/subjects_live_$STAMP.json" --out "$RUN" --demo-list tests/fixtures/DEMO.xml || exit 1
  printf 'R=%s\nBUNDLE=%s\nLISTS=%s\nRUN=%s\n' "$R" "$D/bundle.tgz" "$LISTS" "$RUN" > "$STATE"; chmod 600 "$STATE"
else
  [ "$(sed -n 's/^R=//p' "$STATE")" = "$R" ] || { echo "STOP: $STATE belongs to another fund"; exit 1; }
  BUNDLE=$(sed -n 's/^BUNDLE=//p' "$STATE"); LISTS=$(sed -n 's/^LISTS=//p' "$STATE"); RUN=$(sed -n 's/^RUN=//p' "$STATE")
  # The agent is checked again and unpacked into a fresh folder (agent review 2, m8).
  echo "$AGENT_SHA  $BUNDLE" | sha256sum -c - || { echo "STOP: the agent bundle kept for resuming does not match: $BUNDLE"; exit 1; }
  D="$A/agent_v5_resume_$STAMP"; mkdir -p "$D"; tar -xzf "$BUNDLE" -C "$D" || exit 1
  AGD="$D/agent_v5"
  [ -f "$RUN/summary.json" ] || { echo "STOP: the screening run $RUN is missing"; exit 1; }
  echo "resuming with the screening run $RUN (steps done: $(grep -c '^STEP=' "$STEPS" 2>/dev/null || echo 0))"
fi
AC() { python3 -c 'import json,sys; print([s["commitment"] for s in json.load(open(sys.argv[1]))["subjects"] if s["id"]==sys.argv[2]][0])' "$RUN/summary.json" "$1"; }
B1=$(python3 -c 'import json,sys; b=json.load(open(sys.argv[1]))["batches"]; print(b["1"]["commitment"])' "$RUN/summary.json")

echo; echo "======== A. set-up and launch"
s A.1 call cb-deployer /fund Configure -- "$MGR" "$ADM" "$REV" "$OFF" "$AUD"
s A.2 call_or_done "instrument already listed" cb-deployer /fund AddInstrument -- NOTE-X "Note X, fictional 6-month note" "$CPTY"
s A.3 call_or_done "provider already listed" cb-deployer /fund AddProvider -- ADMIN "$ADM"
s A.4 call_or_done "provider already listed" cb-deployer /fund AddProvider -- BANK "$BANK"
s A.5 call_or_done "provider already listed" cb-deployer /fund AddProvider -- AUDIT "$AUD"
s A.6 call cb-deployer /fund RegisterNominee -- "$R/fund/nominee"
s A.7 expect_fail "the nominee realm has not confirmed itself" cb-deployer /fund Launch
s A.8 call cb-deployer /fund/nominee ConfirmWithFund
s A.12 call cb-deployer /fund SetRoleChangeNoticeDays -- 1
s A.9 call cb-deployer /fund Launch
[ "$(period)" -ge 1 ] || { echo "STOP: the fund has no period after launch"; exit 1; }
s A.10 expect_fail "the operator cannot hold a fund role" cb-deployer /fund/nominee SetOperator -- "$REV"
s A.11 call_or_done "operator already set" cb-deployer /fund/nominee SetOperator -- "$OP"
echo "--- investors ask to be screened (v14)"
s A.13 call_or_done "already asked" cb-inv1 /fund RequestEligibility
s A.14 call_or_done "already asked" cb-inv2 /fund RequestEligibility
s A.15 call_or_done "already asked" cb-inv3 /fund RequestEligibility

echo; echo "======== B. the screening agent's session key (created and registered by the officer)"
agent_pub() { "$G" list -home "$K/keyring" | grep " cb-agent-live " | sed -E 's/.*pub: (gpub1[0-9a-z]+).*/\1/'; }
session_state() { # "ours <expiry>" (a session for this fund, valid for a day more), "other", "none", or "error"
  local out
  out=$("$G" query "auth/accounts/$OFF/session/$AGENT" -remote "$REMOTE" 2>&1)
  if grep -q '^data: ' <<<"$out"; then
    sed '1d; 2s/^data: //' <<<"$out" | python3 -c '
import json, sys, time
try:
    s = json.load(sys.stdin)
    s = s.get("value", s) if isinstance(s, dict) else {}
    paths = s.get("allow_paths") or []
    exp = int(s.get("expires_at") or s.get("BaseSessionAccount", {}).get("expires_at") or 0)
except Exception:
    print("other"); sys.exit()
print("ours %d" % exp if sys.argv[1] in paths and exp > time.time() + 86400 else "other")' "vm/exec:$R/fund"
  elif grep -q "session not found" <<<"$out"; then echo none
  else echo error
  fi
}
session_create() {
  local E PUB OUT S
  PUB=$(agent_pub); [ -n "$PUB" ] || { echo "!! no public key for cb-agent-live"; FAILS=$((FAILS + 1)); return; }
  S=$(session_state)
  case "$S" in
    ours*) echo "the agent's session for this fund exists already (expires at ${S#ours }): kept"; save EXPIRY "${S#ours }"; return;;
    other) # one session per key and officer: an earlier demo's or another fund's is revoked first (agent review 4, I3)
      echo "the agent's key has a session for another path, or one about to expire: revoked first"
      OUT=$(cat "$K/cb-off.pass" | "$G" maketx session revoke -home "$K/keyring" -insecure-password-stdin -pubkey "$PUB" \
        -gas-fee 100000ugnot -gas-wanted 20000000 -chainid "$CHAIN" -remote "$REMOTE" -broadcast cb-off 2>&1)
      grep -q "OK!" <<<"$OUT" || grep -q "session not found" <<<"$OUT" || {
        echo "!! the old session was not revoked: $(grep -m1 -oE 'session[^"]*|unauthorized[^"]*' <<<"$OUT")"; FAILS=$((FAILS + 1)); return; }
      sleep 6;;
    none) ;;
    *) echo "!! no answer about the agent's session"; FAILS=$((FAILS + 1)); return;;
  esac
  E=$(( $(date +%s) + 45 * 86400 )); save EXPIRY "$E"
  OUT=$(cat "$K/cb-off.pass" | "$G" maketx session create -home "$K/keyring" -insecure-password-stdin \
    -pubkey "$PUB" -expires-at "$E" -allow-paths "vm/exec:$R/fund" -spend-limit 20000000ugnot \
    -gas-fee 100000ugnot -gas-wanted 20000000 -chainid "$CHAIN" -remote "$REMOTE" -broadcast cb-off 2>&1)
  grep -E "$SHOW" <<<"$OUT" | head -8
  if ! grep -q "OK!" <<<"$OUT"; then
    # The reason is often past the first lines (agent review 4, I3).
    echo "!! the session was not created: $(grep -m1 -oE 'session key already exists|session already expired|session duration exceeds maximum|collides with existing account|too many sessions' <<<"$OUT" || echo 'see the log')"
    FAILS=$((FAILS + 1)); return
  fi
  sleep 6
}
s B.1 session_create
s B.2 'call cb-off /fund RegisterAgentSession -- "$AGENT" "$(val EXPIRY)"'

echo; echo "======== C. the agent posts list fingerprints and commitments (recommendations only)"
agent_post() { agent post --run "$RUN" --fund "$R/fund" --master "$OFF" --key cb-agent-live --pass-file "$K/cb-agent-live.pass" --home "$K/keyring" --gnokey "$G" --remote "$REMOTE" --chain "$CHAIN" || FAILS=$((FAILS + 1)); }
agent_refused() {
  LAST=$(cat "$K/cb-agent-live.pass" | "$G" maketx call -home "$K/keyring" -insecure-password-stdin -master "$OFF" -pkgpath "$R/fund" -func DecideWallet \
    -args "$INV1" -args true -args 365 -args "$(AC inv-clean)" -gas-fee 60000ugnot -gas-wanted 30000000 -chainid "$CHAIN" -remote "$REMOTE" -broadcast cb-agent-live 2>&1)
  if grep -q "master key required: session keys are refused" <<<"$LAST"; then echo "(refused, as expected: master key required: session keys are refused)"
  else echo "!! THE AGENT'S DECISION WAS NOT REFUSED AS EXPECTED"; grep -E "$SHOW" <<<"$LAST" | head -3; FAILS=$((FAILS + 1)); fi
}
s C.1 agent_post
s C.2 agent_refused
s C.3 expect_fail "no agent screening on file" cb-off /fund DecideWallet -- "$INV4" true 365 "$(AC inv-clean)"

echo; echo "======== D. the compliance officer decides, with her own key"
s D.1 'decide "$INV1" true inv-clean "eligible; agent memo $(AC inv-clean): no candidate"'
s D.2 'decide "$INV2" true inv-near "eligible; agent memo $(AC inv-near): near-match cleared, the date of birth differs"'
s D.3 'decide "$INV3" false inv-listed "not eligible; agent memo $(AC inv-listed): strong match"'
s D.4 'call_or_done "already restricted" cb-off /fund Restrict -- "$INV3" "$(record officer inv-listed-restrict "compliance officer" "restricted; agent memo $(AC inv-listed)")"'
decide_unscreened() { # wallet record-id text reason
  local d; d=$(decided_at "$1")
  [ -n "$d" ] || { FAILS=$((FAILS + 1)); return; }
  if [ "$d" != "0" ]; then echo "$1 was decided already: no second decision"; return; fi
  call cb-off /fund DecideWalletUnscreened -- "$1" true 365 "$(record officer "$2" "compliance officer" "$3")" "$4"
}
s D.5 'decide_unscreened "$NOM" nominee "nominee realm eligible: its code is confirmed with the fund" nominee-realm'

echo; echo "======== E. period 1: subscriptions"
s E.1 faucet cb-inv1 "$INV1" 20000000000
s E.2 faucet cb-inv2 "$INV2" 10000000000
s E.3 faucet cb-inv4 "$INV4" 10000000000
s E.4 call cb-inv1 /tusd Approve -- "$FUND" 20000000000
s E.5 call cb-inv2 /tusd Approve -- "$FUND" 10000000000
s_num E.6 SUB1 call cb-inv1 /fund Subscribe -- 20000000000
s_num E.7 SUB2 call cb-inv2 /fund Subscribe -- 10000000000
s E.8 expect_fail "wallet is not eligible" cb-inv3 /fund Subscribe -- 10000000000
agent_sub() { # subscription-id: the agent records the source of funds (session key), before the officer decides
  local st; st=$("$G" query vm/qrender -data "$R/fund:desk" -remote "$REMOTE" 2>&1)
  if ! grep -qE "^\| $1 \| [0-9,.]+ \| [0-9]+ \| direct \| pending \|" <<<"$st"; then echo "subscription $1 is not pending: no screening needed"; return; fi
  LAST=$(cat "$K/cb-agent-live.pass" | "$G" maketx call -home "$K/keyring" -insecure-password-stdin -master "$OFF" -pkgpath "$R/fund" -func RecommendSubscription \
    -args "$1" -args "$(record agent sub-$1-sof "compliance officer" "prepared by the screening agent: subscription $1, source of funds, the subscriber's own wallet (screened); paid in Test Dollar from the faucet")" \
    -gas-fee 60000ugnot -gas-wanted 30000000 -chainid "$CHAIN" -remote "$REMOTE" -broadcast cb-agent-live 2>&1)
  grep -E "$SHOW" <<<"$LAST" | head -4
  grep -q "OK!" <<<"$LAST" || FAILS=$((FAILS + 1))
}
s E.21 'agent_sub "$(val SUB1)"'
s E.22 'agent_sub "$(val SUB2)"'
s E.9 'call_or_done "subscription is not pending" cb-off /fund DecideSubscription -- "$(val SUB1)" true "$(record officer sub-$(val SUB1) "compliance officer" "subscription $(val SUB1) accepted: source of funds checked")"'
s E.10 'call_or_done "subscription is not pending" cb-off /fund DecideSubscription -- "$(val SUB2)" true "$(record officer sub-$(val SUB2) "compliance officer" "subscription $(val SUB2) accepted: source of funds checked")"'
echo "--- the nominee: a deposit, a pseudonymous sub-account, the officer's batch attestation, the order"
s E.11 call cb-inv4 /tusd Approve -- "$NOM" 10000000000
s E.12 deposit_once 10000000000
s E.13 call cb-op /fund/nominee RegisterSubAccount -- "$SUB"
s E.14 'attest_once 1 "batch of period 1 approved; agent batch commitment $B1"'
s E.15 call_or_done "amount must be positive and within the pool" cb-op /fund/nominee PlaceSubscription -- "$SUB" 10000000000
cycle E 16 0
page "$R/fund:notes/$INV1" 14

echo; echo "======== F. period 2: an investment with two keys, a redemption"
s_num F.1 OUT1 outflow_once NOTE-X 15000000000
s F.2 'expect_fail "valuation reviewer only" cb-mgr /fund ApproveOutflow -- "$(val OUT1)"'
s F.3 'call_or_done "outflow is closed" cb-rev /fund ApproveOutflow -- "$(val OUT1)"'
s F.4 call_or_done "this holder already has an open redemption request" cb-inv2 /fund RequestRedemption -- 1
cycle F 5 15600000000

echo; echo "======== H. replacing a role holder's key (two other role holders, one day's notice)"
complete_role() { # completes the change once its notice has passed; otherwise says when to run again
  local pr; pr=$(answer "$R/fund.PendingRoleChange()") || { FAILS=$((FAILS + 1)); return; }
  if ! grep -q "Role change #$(val ROLE1)" <<<"$pr"; then echo "role change #$(val ROLE1) is no longer pending (done already)"; return; fi
  if grep -q "effective from" <<<"$pr"; then
    local eff; eff=$(sed -nE 's/.*effective from ([^"]*) UTC.*/\1/p' <<<"$pr" | head -1)
    if [ "$(date -u +%s)" -lt "$(date -u -d "$eff" +%s 2>/dev/null || echo 9999999999)" ]; then
      echo "the notice period runs until $eff UTC: run this script again after that to complete step H.6"; NOTYET=1; return
    fi
  fi
  call cb-cpty /fund CompleteRoleChange -- "$(val ROLE1)"
}
s_num H.1 ROLE1 call cb-mgr /fund ProposeRoleChange -- auditor "$AUD2"
s H.2 'expect_fail "the proposer cannot approve its own proposal" cb-mgr /fund ApproveRoleChange -- "$(val ROLE1)"'
s H.3 'expect_fail "manager, administrator, reviewer or compliance officer only" cb-aud /fund ApproveRoleChange -- "$(val ROLE1)"'
s H.4 'call_or_done "already approved" cb-rev /fund ApproveRoleChange -- "$(val ROLE1)"'
s H.5 'expect_fail "the notice period has not passed" cb-cpty /fund CompleteRoleChange -- "$(val ROLE1)"'
NOTYET=0
if ! step_done H.6; then
  complete_role
  if [ "$NOTYET" = 0 ] && [ $FAILS -eq 0 ]; then mark H.6; fi
fi

echo; echo "======== G. pages"
page "$R/fund:" 48
page "$R/fund:notes/$INV2" 14
page "$R/fund:statement/$INV2/$(date -u +%Y)/$(date -u +%m)" 24
page "$R/fund:statement/$INV2/$(date -u +%Y)" 24
page "$R/fund:statement/sub/$SUB/$(date -u +%Y)/$(date -u +%m)" 24
page "$R/fund:notes/sub/$SUB" 14
page "$R/fund:lists" 24
page "$R/fund/nominee:" 30
page "$R/fund:trail" 50
echo; echo "== unexpected failures: $FAILS (steps done: $(grep -c '^STEP=' "$STEPS"))"
echo "fund: https://onyx.testnets.gno.land/r/${R#gno.land/r/}/fund"
echo "log: $K/live_demo_$STAMP.log · agent memos: $RUN · officer and administrator records: $A/officer, $A/administrator (all 600)"
