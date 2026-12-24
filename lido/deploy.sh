#!/usr/bin/env bash
# Lido's own scratch deployment (lido-core/scripts/scratch) pointed at Sepolia. The contracts are
# Lido's, unmodified; lido-core carries tooling patches (git diff there): the key comes from $PK,
# step 0100 takes its gas limit from GAS_LIMIT (Amsterdam), step 0140 skips enabling CSM/CMv2,
# which needs Agent impersonation, and the EDF/CSM/Curated forge sub-deploys get the https RPC URL,
# Amsterdam gas margins, and survive forge failing on a lagging RPC after a complete broadcast.
#
#   Sepolia:  read -s "PK?Private key: " && echo; export PK; lido/deploy.sh
#   Fork:     anvil --fork-url <sepolia> --port 8555 --accounts 0, impersonate the deployer, fund
#             0xf39F…2266 (Lido's fallback key for its forge sub-deploys), then
#             DEPLOYER=<address> RUN_NETWORK=local RPC_URL=http://127.0.0.1:8555 lido/deploy.sh
#   After a failure: RESUME_FROM=<step number> lido/deploy.sh
#
# Addresses land in lido-core/deployed-sepolia-bitty.json. Lido's real Sepolia deployment keeps
# deployed-sepolia.json, so ours gets its own name.
set -euo pipefail
cd "$(dirname "$0")/../lido-core"
# Lido's external modules (EDF, CSM) need solc 0.8.35, newer than the globally installed forge knows.
export PATH="$(cd ../.tools/foundry-1.10.1 && pwd):$PATH"

export RUN_NETWORK="${RUN_NETWORK:-sepolia}"
# Whoever deploys governs: the key's address gets the LDO majority and becomes the oracle member.
if [[ $RUN_NETWORK == sepolia ]]; then
  : "${PK:?export PK first (read -s)}"
  : "${SEPOLIA_RPC_URL:=https://ethereum-sepolia-rpc.publicnode.com}"
  export SEPOLIA_RPC_URL
  DEPLOYER="$(cast wallet address --private-key "$PK")"
fi
: "${DEPLOYER:?on a fork, set DEPLOYER to the impersonated address}"
export DEPLOYER
export RPC_URL="${RPC_URL:-${SEPOLIA_RPC_URL:-}}"

export MODE=scratch
export STEPS_FILE=scratch/steps.json
sed "s/__DEPLOYER__/$DEPLOYER/" ../lido/deploy-params-sepolia.toml > deploy-params-sepolia.rendered.toml
export SCRATCH_DEPLOY_CONFIG=deploy-params-sepolia.rendered.toml
export SKIP_EXTERNAL_MODULE_ENABLE=true
export NETWORK_STATE_FILE="${NETWORK_STATE_FILE:-deployed-sepolia-bitty.json}"
# Sepolia's beacon chain: the oracles count slots from here, so reports line up with real epochs.
export GENESIS_TIME=1655733600
export GENESIS_FORK_VERSION=0x90000069
# The staking-module repo (cloned at develop) already expects the next fork; Sepolia has not scheduled it.
export DEVNET_GLOAS_EPOCH="${DEVNET_GLOAS_EPOCH:-4294967295}"
# Sepolia runs Amsterdam: storing contract code costs several times more gas (EIP-8037), so an 11 KB
# contract already needs ~17M and the largest ~40M; gas above the 16.7M per-transaction cap is allowed
# as state gas. The base fee is a few wei and blocks are nearly empty, so a small tip still gets in,
# and keeps fee cap x gas limit (what the node checks against the balance) affordable.
export GAS_PRIORITY_FEE="${GAS_PRIORITY_FEE:-0.05}"
export GAS_MAX_FEE="${GAS_MAX_FEE:-0.2}"
export GAS_LIMIT="${GAS_LIMIT:-60000000}"
# Lido's forge sub-deploys (circuit breaker, EDF, CSM) price their own transactions; same small tip.
export ETH_PRIORITY_GAS_PRICE="${ETH_PRIORITY_GAS_PRICE:-50000000}" ETH_GAS_PRICE="${ETH_GAS_PRICE:-200000000}"
export SKIP_INTERFACES_CHECK=true SKIP_CONTRACT_SIZE=true SKIP_GAS_REPORT=true SKIP_LINT_SOLIDITY=true
export ALLOW_SKIP_STEPS=true AUTO_CONFIRM=true

# Lido's runner always starts at step 0000, which resets the state file, so after a failure every
# contract would be deployed again. RESUME_FROM=0100 keeps the state file and runs from that step on.
if [[ -n ${RESUME_FROM:-} ]]; then
  [[ -f $NETWORK_STATE_FILE ]] || { echo "no $NETWORK_STATE_FILE to resume from"; exit 1; }
  node -e '
    const fs = require("fs");
    const all = JSON.parse(fs.readFileSync("scripts/scratch/steps.json")).steps;
    const steps = all.filter((s) => s.split("/").pop() >= process.argv[1]);
    if (!steps.length) throw new Error("no step at or after " + process.argv[1]);
    fs.writeFileSync("scripts/scratch/steps-resume.json", JSON.stringify({ steps }, null, 2));
  ' "$RESUME_FROM"
  export STEPS_FILE=scratch/steps-resume.json
else
  rm -f "$NETWORK_STATE_FILE"
fi

yarn_() { npx -y @yarnpkg/cli-dist@4.9.2 "$@"; }
yarn_ hardhat --network "$RUN_NETWORK" run --no-compile scripts/utils/migrate.ts
