#!/usr/bin/env bash
# Copies protocol-store's Sky and Across adapters as version 1.3.1. A smart wallet that already has
# one of them can only be moved to a higher version (upgradeProtocol), and these name other tokens.
set -euo pipefail
cd "$(dirname "$0")"
for n in SkyV1Protocol AcrossBridgeProtocol; do
  sed -e 's#"\.\./#"store/#g' -e 's/return 1_003_000;/return 1_003_001;/' "../lib/protocol-store/src/protocols/$n.sol" > "src/$n.sol"
  [ "$(grep -c 'return 1_003_001;' "src/$n.sol")" = 1 ] || { echo "$n: version line not found" >&2; exit 1; }
done
