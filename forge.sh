#!/usr/bin/env bash
# forge script on Sepolia with what Sepolia now needs:
#   - forge 1.10.1 (.tools): the global forge predates Amsterdam's gas rules.
#   - --gas-estimate-multiplier 300: a transaction that calls a contract deployed earlier in the same
#     script can't be estimated by the node, so forge falls back to its own simulation, which
#     underprices Amsterdam's storage writes (EIP-8037). Only gas used is paid.
#   - a 0.05 gwei tip under a 0.2 gwei cap: Sepolia's base fee is a few wei, and Amsterdam makes
#     deployments several times more gas.
#
#   read -s "PK?Private key: " && echo; export PK
#   ./forge.sh aave script/DeployAaveSepolia.s.sol
#   ./forge.sh lib/protocol-store script/DeploySepoliaYield.s.sol
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
dir="${1:?usage: forge.sh <project dir> <script>}"; script="${2:?usage: forge.sh <project dir> <script>}"; shift 2
: "${PK:?export PK first (read -s)}"
cd "$here/$dir"
exec "$here/.tools/foundry-1.10.1/forge" script "$script" \
  --rpc-url "${SEPOLIA_RPC_URL:-https://ethereum-sepolia-rpc.publicnode.com}" \
  --private-key "$PK" --broadcast --slow \
  --with-gas-price "${GAS_PRICE:-0.2gwei}" --priority-gas-price "${PRIORITY_GAS_PRICE:-0.05gwei}" \
  --gas-estimate-multiplier 300 "$@"
