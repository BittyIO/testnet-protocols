#!/usr/bin/env bash
# Runs one of lido-core/scripts/bitty/*.ts against our Sepolia Lido.
#
#   read -s "PK?Private key: " && echo; export PK; lido/run.sh activate
#   lido/run.sh report                      # one oracle report: finalizes withdrawals, pays EL rewards
#   DEPLOYER=<address> RUN_NETWORK=local RPC_URL=http://127.0.0.1:8555 lido/run.sh activate    # fork
set -euo pipefail
cd "$(dirname "$0")/../lido-core"
script="scripts/bitty/${1:?usage: lido/run.sh <activate|report|...>}.ts"
shift

export RUN_NETWORK="${RUN_NETWORK:-sepolia}"
if [[ $RUN_NETWORK == sepolia ]]; then
  : "${PK:?export PK first (read -s)}"
  export SEPOLIA_RPC_URL="${SEPOLIA_RPC_URL:-https://ethereum-sepolia-rpc.publicnode.com}"
  DEPLOYER="$(cast wallet address --private-key "$PK")"
fi
: "${DEPLOYER:?on a fork, set DEPLOYER to the impersonated address}"
export DEPLOYER
export RPC_URL="${RPC_URL:-${SEPOLIA_RPC_URL:-}}"
export NETWORK_STATE_FILE="${NETWORK_STATE_FILE:-deployed-sepolia-bitty.json}"
export SKIP_INTERFACES_CHECK=true SKIP_CONTRACT_SIZE=true SKIP_GAS_REPORT=true SKIP_LINT_SOLIDITY=true

npx -y @yarnpkg/cli-dist@4.9.2 hardhat --network "$RUN_NETWORK" run --no-compile "$script" "$@"
