#!/usr/bin/env bash
# Copies protocol-store's CoW adapter as version 1.1.1: a smart wallet that has one already can only be
# moved to a higher version (upgradeProtocol).
set -euo pipefail
cd "$(dirname "$0")"
f=src/bitty/CoWSwapV1Protocol.sol
sed -e 's#"\.\./\.\./#"store/#g' -e 's/return 1_001_000;/return 1_001_001;/' ../lib/protocol-store/src/protocols/cowswap/CoWSwapV1Protocol.sol > $f
[ "$(grep -c 'return 1_001_001;' $f)" = 1 ] || { echo "version line not found" >&2; exit 1; }
