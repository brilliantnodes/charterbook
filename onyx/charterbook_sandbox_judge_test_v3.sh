#!/usr/bin/env bash
# charterbook_sandbox_judge_test_v3.sh - walks the sandbox as a judge would (the server, as root).
# v3 = v2 for the v15 sandbox.
# v2 = v1 with the normal fee (0.1 GNOT a call, not 1) and 10 GNOT of gas money: v1 ran out after three calls.
# Creates a brand-new key (judge-test-<stamp>), gives it 10 testnet GNOT for gas from cb-deployer, then
# with that key only: claims Test Dollar, asks to be screened, waits for the desk's screening and
# decision, approves and subscribes one lot, waits for the settlement, and prints its contract note and
# monthly statement. Nothing else is signed. It takes up to about 20 minutes (the desk runs every 3
# minutes and a period runs at least 10).
# Testnet only. Log: /opt/charterbook/keys/sandbox_judge_test_<stamp>.log
set -uo pipefail
G=/opt/gno-onyx/v1.8.0-rc.1/gnokey
GSHA=cd66b953213e3f7a1c8d62282769aa94bddc6cceb98ddf35c87e3d5e398b57b2
K=/opt/charterbook/keys
REMOTE=https://rpc.onyx.testnets.gno.land:443
CHAIN=onyx-1
STAMP=$(date -u +%Y%m%d_%H%M%S)
exec > >(tee -a "$K/sandbox_judge_test_v3_$STAMP.log") 2>&1
echo "$GSHA  $G" | sha256sum -c - >/dev/null || { echo "gnokey checksum MISMATCH"; exit 1; }
R=$(sed -n 's/^R=//p' "$K/live_fund_v15_charterbook15_sandbox.env" | head -1)
[[ "$R" == */charterbook15_sandbox ]] || { echo "STOP: no sandbox fund file"; exit 1; }
NAME="judge-test-$STAMP"
umask 077
head -c 32 /dev/urandom | base64 | tr -d '/+=' > "$K/$NAME.pass"
PW=$(cat "$K/$NAME.pass"); printf '%s\n%s\n' "$PW" "$PW" | "$G" add -home "$K/keyring" -insecure-password-stdin "$NAME" > "$K/create_$NAME.txt" 2>&1; PW=
J=$("$G" list -home "$K/keyring" | grep " $NAME " | sed -E 's/.*addr: (g1[0-9a-z]+).*/\1/')
[ -n "$J" ] || { echo "STOP: key not created"; exit 1; }
echo "judge wallet: $J"
cat "$K/cb-deployer.pass" | "$G" maketx send -home "$K/keyring" -insecure-password-stdin -to "$J" -send 10000000ugnot \
  -gas-fee 100000ugnot -gas-wanted 3000000 -chainid "$CHAIN" -remote "$REMOTE" -broadcast cb-deployer | grep -E "OK!|rror"
sleep 8
jc() { echo "### judge: $1.$2 ${*:3}"
  cat "$K/$NAME.pass" | "$G" maketx call -home "$K/keyring" -insecure-password-stdin -pkgpath "$R$1" -func "$2" "${@:3}" \
    -gas-fee 100000ugnot -gas-wanted 50000000 -chainid "$CHAIN" -remote "$REMOTE" -broadcast "$NAME" 2>&1 | grep -E "^\(|OK!|TX HASH|panic:" | head -4; sleep 6; }
q() { "$G" query vm/qeval -data "$R/fund.$1" -remote "$REMOTE" 2>&1 | tail -1; }
page() { "$G" query vm/qrender -data "$R/fund:$1" -remote "$REMOTE" 2>&1 | sed '1d; 2s/^data: //'; }
FUND=$(q 'Address()' | sed -nE 's/.*"(g1[0-9a-z]+)".*/\1/p')
jc /tusd Faucet
jc /fund Subscribe -args 10000000000
echo "(expected: refused, the wallet is not eligible yet)"
jc /fund RequestEligibility
echo "== waiting for the desk's screening and decision"
eligible_now() { "$G" query vm/qeval -data "$R/fund.WalletStatus(\"$J\")" -remote "$REMOTE" 2>&1 | sed -n '2s/^data: //p' | grep -q "^(true bool)"; }
for i in $(seq 1 30); do eligible_now && break; sleep 30; done
"$G" query vm/qeval -data "$R/fund.WalletStatus(\"$J\")" -remote "$REMOTE" 2>&1 | sed -n '2,4p'
jc /tusd Approve -args "$FUND" -args 10000000000
jc /fund Subscribe -args 10000000000
echo "== waiting for acceptance and settlement"
for i in $(seq 1 40); do
  page "notes/$J" | grep -q "| Subscription |" && break
  sleep 30
done
echo "== contract notes"; page "notes/$J" | grep -E "^\| \[|Holder"
echo "== monthly statement"; page "statement/$J/$(date -u +%Y)/$(date -u +%m)" | grep -E "^- "
echo "== the trail (newest first)"; page trail | grep -E "^\| [0-9]" | head -12
echo "judge wallet $J · log $K/sandbox_judge_test_v3_$STAMP.log"
