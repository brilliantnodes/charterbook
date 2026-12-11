#!/usr/bin/env bash
# charterbook_sandbox_setup_v2.sh - the Charterbook v15 sandbox fund on Onyx, set-up (the server, as root).
# v2 = v1 for the v15 sandbox (.../charterbook15_sandbox/), its own state files, and the agent's session for
# the old sandbox revoked before the new one is created (one session per key and officer).
# The sandbox is the same v15 bundle as the entry, at .../charterbook15_sandbox/, so that anyone can try
# the fund: claim Test Dollar, ask to be screened, subscribe, and see their own contract note and
# statements. Its roles are held by the sandbox's own keys (sbx-*), which a script on this server, the
# sandbox desk (charterbook_sandbox_desk_v2.sh, every few minutes from cron), uses to screen, decide and
# settle. The factsheet says so at the top (SetDeskNote). The entry fund's keys are not used here.
# Runs after: CB_NAME=charterbook15_sandbox /opt/charterbook/keys/charterbook_live_deploy_v10.sh
# and after charterbook_live_demo_v10.sh has installed the screening agent v5 (its bundle is reused,
# SHA-256 checked).
# Steps (each runs once; run again after a failure, done steps are skipped):
#   S.1-S.6 configure, list NOTE-X (never invested: the sandbox holds cash only), providers, the
#           crystallisation minimum (0) and the desk note;  S.7 launch;
#   S.8-S.9 the agent's session key (sbx-agent, limited to the sandbox fund, 45 days), registered;
#   S.10    the six official list fingerprints posted by the agent.
# Testnet only; fictional fund. Log: /opt/charterbook/keys/sandbox_setup_<stamp>.log
set -uo pipefail
G=/opt/gno-onyx/v1.8.0-rc.1/gnokey
GSHA=cd66b953213e3f7a1c8d62282769aa94bddc6cceb98ddf35c87e3d5e398b57b2
K=/opt/charterbook/keys
A=/opt/charterbook/agent
REMOTE=https://rpc.onyx.testnets.gno.land:443
CHAIN=onyx-1
AGENT_SHA=801e738e1f1f2adaadba9ee8773e79d47a69f3ebad476eb11eb27cd96b154acb
FUND_BUNDLE=f22dc908898aad1a72b4e5f525211f55037a73ea23e336afd84d4547de5c67fc
FUNDENV="$K/live_fund_v15_charterbook15_sandbox.env"
STEPS="$A/sandbox_steps_v2.env"
STAMP=$(date -u +%Y%m%d_%H%M%S)
NOTE="Sandbox: every role in this fund is run by a script on the team's server, so that you can try it yourself. In the main Charterbook fund, people hold these keys."
mkdir -p "$A" && chmod 700 "$A"
exec > >(tee -a "$K/sandbox_setup_$STAMP.log") 2>&1
echo "$GSHA  $G" | sha256sum -c - >/dev/null || { echo "gnokey checksum MISMATCH"; exit 1; }
R=$(sed -n 's/^R=//p' "$FUNDENV" 2>/dev/null | head -1)
[ -n "$R" ] || { echo "STOP: $FUNDENV is missing: run CB_NAME=charterbook15_sandbox charterbook_live_deploy_v10.sh first"; exit 1; }
[ "$(sed -n 's/^BUNDLE=//p' "$FUNDENV" | head -1)" = "$FUND_BUNDLE" ] || { echo "STOP: $FUNDENV is not for the v15 bundle"; exit 1; }
[[ "$R" == */charterbook15_sandbox ]] || { echo "STOP: $FUNDENV names $R, not the v15 sandbox"; exit 1; }
AD() { grep "^$1 " "$K/live_addresses.txt" | cut -d' ' -f2; }
DEP=$(AD cb-deployer); MGR=$(AD sbx-mgr); ADM=$(AD sbx-admin); REV=$(AD sbx-rev); OFF=$(AD sbx-off); AUD=$(AD sbx-aud)
BANK=$(AD sbx-bank); CPTY=$(AD sbx-cpty); AGENT=$(AD sbx-agent)
for v in DEP MGR ADM REV OFF AUD BANK CPTY AGENT; do [ -n "${!v}" ] || { echo "STOP: no address for $v in $K/live_addresses.txt"; exit 1; }; done
SHOW='^\(|OK!|TX HASH|HEIGHT|GAS USED|panic:|[Ee]rror|not permitted|insufficient'
FAILS=0
call() { # key pkg func [gas] -- args...
  local key=$1 pkg=$2 fn=$3 gas=50000000; shift 3
  if [ "${1:-}" != "--" ] && [ -n "${1:-}" ]; then gas=$1; shift; fi
  [ "${1:-}" = "--" ] && shift
  local a=(); for x in "$@"; do a+=(-args "$x"); done
  echo; echo "### $key  $pkg.$fn $*"
  LAST=$(cat "$K/$key.pass" | "$G" maketx call -home "$K/keyring" -insecure-password-stdin -pkgpath "$R$pkg" -func "$fn" "${a[@]}" \
    -gas-fee $((gas / 500))ugnot -gas-wanted "$gas" -chainid "$CHAIN" -remote "$REMOTE" -broadcast "$key" 2>&1)
  grep -E "$SHOW" <<<"$LAST" | grep -v '^ *[0-9]* */' | head -8
  grep -q "OK!" <<<"$LAST" || { echo "!! FAILED"; FAILS=$((FAILS + 1)); }
}
step_done() { grep -qx "STEP=$1" "$STEPS" 2>/dev/null; }
s() { local id=$1; shift; if step_done "$id"; then echo "[step $id: done before, skipped]"; return; fi
  echo; echo "[step $id]"; local before=$FAILS; if [ $# -eq 1 ]; then eval "$1"; else "$@"; fi
  if [ $FAILS -eq $before ]; then echo "STEP=$id" >> "$STEPS"; chmod 600 "$STEPS"
  else echo "STOP at step $id. Fix the cause and run again (done steps are skipped)."; exit 1; fi; }
q() { "$G" query vm/qeval -data "$1" -remote "$REMOTE" 2>&1; }

# The code at R must be the deployed bundle, file by file.
n=0; bad=0
while read -r line; do
  p=${line%% *}; want=${line##* }
  got=$("$G" query vm/qfile -data "$p" -remote "$REMOTE" 2>&1)
  grep -q '^data: ' <<<"$got" || { echo "STOP: could not read $p"; exit 1; }
  got=$(sed '1d; 2s/^data: //' <<<"$got" | { c=$(cat); printf '%s' "$c"; } | sha256sum | cut -d' ' -f1)
  n=$((n + 1)); [ "$got" = "$want" ] || bad=$((bad + 1))
done < <(sed -n 's/^FILE=//p' "$FUNDENV")
[ $n -ge 20 ] && [ $bad -eq 0 ] || { echo "STOP: the code at $R is not the deployed v15 bundle ($n files, $bad differ)"; exit 1; }
echo "code at $R checked: $n files"

# The screening agent: the bundle the demo installed, checked again, unpacked for the desk.
AB=$(ls -t "$A"/agent_v5_*/bundle.tgz 2>/dev/null | head -1)
[ -n "$AB" ] || { echo "STOP: no agent bundle under $A: run charterbook_live_demo_v10.sh first"; exit 1; }
echo "$AGENT_SHA  $AB" | sha256sum -c - || { echo "STOP: agent bundle checksum MISMATCH"; exit 1; }
D="$A/sbx_agent"; if [ ! -d "$D/agent_v5" ]; then mkdir -p "$D" && tar -xzf "$AB" -C "$D" || exit 1; fi
cp "$AB" "$D/bundle.tgz"
agent() { (cd "$D/agent_v5" && python3 -m charterbook_agent "$@"); }

s S.1 call cb-deployer /fund Configure -- "$MGR" "$ADM" "$REV" "$OFF" "$AUD"
s S.2 call cb-deployer /fund AddInstrument -- NOTE-X "Note X, fictional (the sandbox holds cash only)" "$CPTY"
s S.3 call cb-deployer /fund AddProvider -- ADMIN "$ADM"
s S.4 call cb-deployer /fund AddProvider -- BANK "$BANK"
s S.5 call cb-deployer /fund SetCrystalliseMinDays -- 0
s S.6 call cb-deployer /fund SetDeskNote -- "$NOTE"
s S.7 call cb-deployer /fund Launch

agent_pub() { "$G" list -home "$K/keyring" | grep " sbx-agent " | sed -E 's/.*pub: (gpub1[0-9a-z]+).*/\1/'; }
session_create() {
  local PUB OUT E
  PUB=$(agent_pub); [ -n "$PUB" ] || { echo "!! no public key for sbx-agent"; FAILS=$((FAILS + 1)); return; }
  # one session per key and officer: the v14 sandbox's session is revoked first
  OUT=$(cat "$K/sbx-off.pass" | "$G" maketx session revoke -home "$K/keyring" -insecure-password-stdin -pubkey "$PUB" \
    -gas-fee 100000ugnot -gas-wanted 20000000 -chainid "$CHAIN" -remote "$REMOTE" -broadcast sbx-off 2>&1)
  grep -q "OK!" <<<"$OUT" && { echo "the agent's earlier session revoked"; sleep 6; }
  E=$(( $(date +%s) + 45 * 86400 )); echo "EXPIRY=$E" > "$A/sandbox_session_v2.env"; chmod 600 "$A/sandbox_session_v2.env"
  OUT=$(cat "$K/sbx-off.pass" | "$G" maketx session create -home "$K/keyring" -insecure-password-stdin \
    -pubkey "$PUB" -expires-at "$E" -allow-paths "vm/exec:$R/fund" -spend-limit 50000000ugnot \
    -gas-fee 100000ugnot -gas-wanted 20000000 -chainid "$CHAIN" -remote "$REMOTE" -broadcast sbx-off 2>&1)
  grep -E "$SHOW" <<<"$OUT" | head -6
  grep -q "OK!" <<<"$OUT" || { echo "!! the session was not created: $(grep -m1 -oE 'session[^"]*' <<<"$OUT")"; FAILS=$((FAILS + 1)); return; }
  sleep 6
}
s S.8 session_create
s S.9 'call sbx-off /fund RegisterAgentSession -- "$AGENT" "$(sed -n "s/^EXPIRY=//p" "$A/sandbox_session_v2.env")"'

post_lists() {
  local L RUN
  L=$(agent download --out "$A/sbx_lists" | tail -1)
  [ -f "$L/manifest.json" ] || { echo "!! list download failed"; FAILS=$((FAILS + 1)); return; }
  echo "[]" > "$A/sbx_empty.json"
  RUN="$A/sbx_runs/lists_$STAMP"; mkdir -p "$A/sbx_runs"
  agent screen --lists "$L" --subjects "$A/sbx_empty.json" --out "$RUN" || { FAILS=$((FAILS + 1)); return; }
  agent post --run "$RUN" --fund "$R/fund" --master "$OFF" --key sbx-agent --pass-file "$K/sbx-agent.pass" --home "$K/keyring" --gnokey "$G" --remote "$REMOTE" --chain "$CHAIN" || FAILS=$((FAILS + 1))
  echo "LISTS=$L" > "$A/sandbox_lists_v2.env"; chmod 600 "$A/sandbox_lists_v2.env"
}
s S.10 post_lists

echo; echo "== sandbox ready: https://onyx.testnets.gno.land/r/${R#gno.land/r/}/fund"
echo "== next: start the desk from cron (every 3 minutes):"
echo "   ( crontab -l 2>/dev/null; echo '*/3 * * * * /opt/charterbook/keys/charterbook_sandbox_desk_v2.sh >> /opt/charterbook/keys/sandbox_desk.log 2>&1' ) | crontab -"
echo "unexpected failures: $FAILS"
