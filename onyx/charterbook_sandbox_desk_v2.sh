#!/usr/bin/env bash
# charterbook_sandbox_desk_v2.sh - the Charterbook sandbox desk (the server, as root, from cron every 3 minutes).
# v2 = v1 for the v15 sandbox (.../charterbook15_sandbox/), with its own lock and state files.
# It plays the sandbox fund's roles with the sandbox's own keys (sbx-*), so that anyone can try the fund:
#   1. requests for eligibility: the screening agent screens each waiting wallet (its address against
#      the digital-currency addresses on the six official lists; the sandbox has no identity data, so
#      the agent refers every wallet to the officer) and posts its commitment (RecommendWallet, session
#      key); then the officer key decides: eligible for 30 days, or not eligible and restricted when the
#      address is listed;
#   2. pending subscriptions: the agent records the source of funds (RecommendSubscription), then the
#      officer key accepts;
#   3. settlement: once the period has run 10 minutes and holds an accepted subscription or a
#      redemption request, the administrator key cuts off and proposes the NAV (NOTE-X at 0: the
#      sandbox holds cash only), the reviewer key approves it, and the period is settled.
# Every call is a normal signed transaction; the trail shows each step. One run at a time (flock).
# Lists are downloaded again, and their fingerprints posted, once a day.
# Testnet only. Log: /opt/charterbook/keys/sandbox_desk.log (from cron); records: /opt/charterbook/agent/sbx_* (600).
set -uo pipefail
exec 9>/opt/charterbook/agent/sandbox_desk_v2.lock
flock -n 9 || { echo "$(date -u +%FT%TZ) another desk run is in progress"; exit 0; }
G=/opt/gno-onyx/v1.8.0-rc.1/gnokey
GSHA=cd66b953213e3f7a1c8d62282769aa94bddc6cceb98ddf35c87e3d5e398b57b2
K=/opt/charterbook/keys
A=/opt/charterbook/agent
REMOTE=https://rpc.onyx.testnets.gno.land:443
CHAIN=onyx-1
FUNDENV="$K/live_fund_v15_charterbook15_sandbox.env"
MIN_PERIOD_SECONDS=600
STAMP=$(date -u +%Y%m%d_%H%M%S)
echo "== $(date -u +%FT%TZ) desk run"
echo "$GSHA  $G" | sha256sum -c - >/dev/null || { echo "gnokey checksum MISMATCH"; exit 1; }
R=$(sed -n 's/^R=//p' "$FUNDENV" | head -1)
[[ "$R" == */charterbook15_sandbox ]] || { echo "STOP: no sandbox fund file"; exit 1; }
AD() { grep "^$1 " "$K/live_addresses.txt" | cut -d' ' -f2; }
OFF=$(AD sbx-off)
[ -n "$OFF" ] || { echo "STOP: no sbx-off address"; exit 1; }
D="$A/sbx_agent/agent_v5"
[ -d "$D" ] || { echo "STOP: the agent is not installed: run charterbook_sandbox_setup_v2.sh"; exit 1; }
agent() { (cd "$D" && python3 -m charterbook_agent "$@"); }
SHOW='OK!|TX HASH|HEIGHT|panic:|[Ee]rror|insufficient'
call() { # key func gas -- args...   (master: sbx-off for the agent's session key)
  local key=$1 fn=$2 gas=$3; shift 4
  local a=(); for x in "$@"; do a+=(-args "$x"); done
  local m=(); [ "$key" = sbx-agent ] && m=(-master "$OFF")
  echo "### $key $fn $*"
  LAST=$(cat "$K/$key.pass" | "$G" maketx call -home "$K/keyring" -insecure-password-stdin "${m[@]}" -pkgpath "$R/fund" -func "$fn" "${a[@]}" \
    -gas-fee $((gas / 500))ugnot -gas-wanted "$gas" -chainid "$CHAIN" -remote "$REMOTE" -broadcast "$key" 2>&1)
  grep -E "$SHOW" <<<"$LAST" | grep -v '^ *[0-9]* */' | head -4
  grep -q "OK!" <<<"$LAST"
}
q() { "$G" query vm/qeval -data "$R/fund.$1" -remote "$REMOTE" 2>&1 | sed -n '2,$p'; }
page() { "$G" query vm/qrender -data "$R/fund:$1" -remote "$REMOTE" 2>&1 | sed '1d; 2s/^data: //'; }
record() { # id role text -> a salted record's commitment (64 hex), or nothing
  local c; c=$(agent record --out "$A/sbx_records/$STAMP/$1.json" --role "$2" --text "$3" 2>/dev/null | tail -1)
  [[ "$c" =~ ^[0-9a-f]{64}$ ]] && echo "$c"
}

# Once a day: fresh lists and their fingerprints.
L=$(sed -n 's/^LISTS=//p' "$A/sandbox_lists_v2.env" 2>/dev/null)
if [ -z "$L" ] || [ "$(date -u -r "$L/manifest.json" +%F 2>/dev/null)" != "$(date -u +%F)" ]; then
  NL=$(agent download --out "$A/sbx_lists" | tail -1)
  if [ -f "$NL/manifest.json" ]; then
    L=$NL; echo "LISTS=$L" > "$A/sandbox_lists_v2.env"
    echo "[]" > "$A/sbx_empty.json"; RUN="$A/sbx_runs/lists_$STAMP"; mkdir -p "$A/sbx_runs"
    agent screen --lists "$L" --subjects "$A/sbx_empty.json" --out "$RUN" >/dev/null && \
      agent post --run "$RUN" --fund "$R/fund" --master "$OFF" --key sbx-agent --pass-file "$K/sbx-agent.pass" --home "$K/keyring" --gnokey "$G" --remote "$REMOTE" --chain "$CHAIN" | tail -3
  else echo "list download failed: keeping the lists of $(date -u -r "$L/manifest.json" +%F 2>/dev/null)"; fi
fi
[ -f "$L/manifest.json" ] || { echo "STOP: no lists"; exit 1; }

# 1. requests for eligibility
REQ=$(q 'OpenRequests(10)' | sed -nE 's/^data: \("([^"]*)" string\).*/\1/p')
for W in ${REQ//,/ }; do
  [[ "$W" =~ ^g1[0-9a-z]{38}$ ]] || continue
  ID="w-${W:3:10}-$STAMP"; ID=${ID:0:40}
  printf '[{"id": "%s", "wallet": "%s", "name": "", "kind": "", "source_addresses": ["%s"]}]\n' "$ID" "$W" "$W" > "$A/sbx_subject_$STAMP.json"
  RUN="$A/sbx_runs/$ID"
  agent screen --lists "$L" --subjects "$A/sbx_subject_$STAMP.json" --out "$RUN" >/dev/null || { echo "!! screening failed for $W"; continue; }
  C=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["subjects"][0]["commitment"])' "$RUN/summary.json")
  REC=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["memo"]["recommendation"])' "$RUN/$ID.json")
  call sbx-agent RecommendWallet 30000000 -- "$W" "$C" || { echo "!! the agent's recommendation did not land for $W"; continue; }
  sleep 6
  if [[ "$REC" == not\ eligible* ]]; then
    CM=$(record "$ID" "compliance officer" "sandbox desk: not eligible, the wallet address is on an official list; agent memo $C") || { echo "!! no record"; continue; }
    call sbx-off DecideWallet 30000000 -- "$W" false 30 "$CM"
    sleep 6
    CM=$(record "$ID-restrict" "compliance officer" "sandbox desk: restricted, listed address; agent memo $C") && call sbx-off Restrict 30000000 -- "$W" "$CM"
  else
    CM=$(record "$ID" "compliance officer" "sandbox desk: eligible for 30 days, the wallet address is not on any of the six official lists; the sandbox holds no identity data; agent memo $C") || { echo "!! no record"; continue; }
    call sbx-off DecideWallet 30000000 -- "$W" true 30 "$CM"
  fi
  sleep 6
done

# 2. pending subscriptions
DESK=$(page desk)
for SID in $(sed -nE 's/^\| ([0-9]+) \| [0-9,.]+ \| [0-9]+ \| direct \| pending \|.*/\1/p' <<<"$DESK"); do
  C=$(record "sub-$SID-agent" "compliance officer" "prepared by the screening agent: sandbox subscription #$SID is paid from the subscriber's own wallet, whose address was screened when it was found eligible; the money comes from the Test Dollar faucet") || continue
  call sbx-agent RecommendSubscription 30000000 -- "$SID" "$C" && sleep 6
  CM=$(record "sub-$SID" "compliance officer" "sandbox desk: subscription #$SID accepted, source of funds recorded by the agent") || continue
  call sbx-off DecideSubscription 40000000 -- "$SID" true "$CM"
  sleep 6
done

# 3. settlement
PER=$(q 'CurrentPeriod()')
N=$(sed -nE 's/.*\(([0-9]+) int64\).*/\1/p' <<<"$PER" | head -1)
OPEN=$(grep -c "(true bool)" <<<"$PER")
DESK=$(page desk)
STATE=$(sed -nE 's/^Period \*\*[0-9]+\*\*: (.*)\.$/\1/p' <<<"$DESK" | head -1)
WORK=$(grep -cE '^\| [0-9]+ \| [0-9,.]+ \| [0-9]+ \| direct \| approved \||^\| [0-9]+ \| .* \| direct \| [0-9]+ \|$' <<<"$DESK")
OPENED=$(sed -n "s/^OPENED_$N=//p" "$A/sandbox_periods_v2.env" 2>/dev/null | tail -1)
[ -n "$OPENED" ] || { OPENED=$(date +%s); echo "OPENED_$N=$OPENED" >> "$A/sandbox_periods_v2.env"; }
AGE=$(( $(date +%s) - OPENED ))
echo "period $N ($STATE), open=$OPEN, orders to deal: $WORK, age ${AGE}s"
if [ "$STATE" = "Open" ] && [ "$WORK" -gt 0 ] && [ $AGE -ge $MIN_PERIOD_SECONDS ]; then
  call sbx-admin CutOff 30000000 -- && sleep 6 && STATE="Cut-off"
fi
if [ "$STATE" = "Cut-off" ]; then
  CM=$(record "nav-p$N" "administrator" "sandbox desk valuation: the sandbox holds cash only; NOTE-X 0") && call sbx-admin ProposeNAV 60000000 -- "NOTE-X=0" "$CM" && sleep 6
  DESK=$(page desk); STATE=$(sed -nE 's/^Period \*\*[0-9]+\*\*: (.*)\.$/\1/p' <<<"$DESK" | head -1)
fi
if [ "$STATE" = "NAV proposed" ]; then
  P=$(sed -nE 's/^## NAV proposal ([0-9]+)$/\1/p' <<<"$DESK" | head -1)
  ACK=false; grep -q "needs acknowledgement" <<<"$DESK" && ACK=true
  [ -n "$P" ] && call sbx-rev ApproveNAV 60000000 -- "$P" "$ACK" && sleep 6 && STATE="Settling"
fi
if [ "$STATE" = "Settling" ]; then
  for i in $(seq 1 30); do
    call sbx-cpty Settle 400000000 -- 10 || break
    grep -q "period settled" <<<"$LAST" && { echo "OPENED_$((N + 1))=$(date +%s)" >> "$A/sandbox_periods_v2.env"; break; }
    sleep 6
  done
fi
echo "== done $(date -u +%FT%TZ)"
