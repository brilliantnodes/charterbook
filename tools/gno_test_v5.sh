#!/usr/bin/env bash
# Runs the Charterbook fund tests with gno v1.8.0-rc.1.
# Usage: tools/gno_test_v5.sh [flags] [package ...]   (default tree src_v15, all four packages; SRC=history/src_v14 for another)
# v5: default tree src_v15. v4: default src_v14. v3: a flag that takes a value may be written "-run X" as well as "-run=X".
# Needs: gno installed (go install github.com/gnolang/gno/gnovm/cmd/gno@v1.8.0-rc.1).
# It copies the source tree and the gno example packages into a scratch workspace,
# so nothing in the repo is changed.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
export GNOROOT=${GNOROOT:-$(go env GOMODCACHE)/github.com/gnolang/gno@v1.8.0-rc.1}
export PATH=$PATH:$(go env GOPATH)/bin
WS=${WS:-/tmp/charterbook_test_ws}
rm -rf "$WS"
mkdir -p "$WS/_deps"
cp -r "$REPO/${SRC:-src_v15}/." "$WS/"
cp -r "$GNOROOT/examples/gno.land" "$WS/_deps/"
chmod -R u+w "$WS"
touch "$WS/gnowork.toml"
cd "$WS"
# With no package among the arguments (flags only, or nothing), test all four.
# Split flags (with the value of -run, -timeout, -count) from packages.
flags=(); pkgs=(); want=""
for a in "$@"; do
  if [ -n "$want" ]; then flags+=("$a"); want=""; continue; fi
  case "$a" in
    -run|-timeout|-count) flags+=("$a"); want=1 ;;
    -*) flags+=("$a") ;;
    *) pkgs+=("$a") ;;
  esac
done
[ ${#pkgs[@]} -eq 0 ] && pkgs=(./fundmath/ ./tusd/ ./fund/ ./nominee/)
# One gno invocation per package: tusd registers itself in grc20reg at init,
# and a shared run would register it twice.
status=0
for p in "${pkgs[@]}"; do gno test "${flags[@]}" "$p" || status=1; done
exit $status
