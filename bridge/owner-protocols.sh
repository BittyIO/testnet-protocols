#!/usr/bin/env bash
# On the Mac with the key that deployed Aave and Sky on Sepolia (0x02b7...C530): both take Bitty's test coins.
# It asks for the key without showing it. Or takes it from $PK: PK=$PK bridge/owner-protocols.sh Run again after a failure: what is done is skipped.
# The guards are the other script, owner-guard.sh; the order does not matter.
set -euo pipefail
cd "$(dirname "$0")"
[ -x ../.tools/foundry-1.10.1/cast ] || ../setup.sh tools
export PATH="$PWD/../.tools/foundry-1.10.1:$PATH"
R=https://ethereum-sepolia-rpc.publicnode.com
ACL=0x8415537EaDDA1aAAf6443729fCac736E28514c78
DATA=0xf5f40b9943ebd5281B23a0F873d06D9E030520be
VAT=0x55AF406Cf7C4e259a44C231B68F5fB8B385cb663
TUSDC=0xEDa57f3871A2B416dcd2fCF1aE165B5216B715f7
at() { sed -n "s/.*\"$2\": \"\(0x[0-9a-fA-F]*\)\".*/\1/p" "deployments/$1.json"; }
ask() { # <address> <what>
  [ -n "${PK:-}" ] || { read -r -s -p "Private key of $1 ($2): " PK; echo; }
  export PK
  local got; got=$(cast wallet address --private-key "$PK" 2>/dev/null || true)
  [ "$(tr A-Z a-z <<<"$got")" = "$(tr A-Z a-z <<<"$1")" ] || { echo "That is not the key of $1." >&2; exit 1; }
}
send() { local what=$1; shift; echo "$what"; cast send "$@" --rpc-url $R --private-key "$PK" --gas-limit "$GAS" | grep -E '^(status|transactionHash)' | tee /dev/stderr | grep -q 'status.*1' || { echo "failed: $what" >&2; exit 1; }; }

aave=$(cast call $DATA 'getReserveTokensAddresses(address)(address,address,address)' $TUSDC --rpc-url $R | head -1)
ilk=$(cast call "$(at sepolia SkyPsm)" 'ilk()(bytes32)' --rpc-url $R)
sky=$(cast call $VAT 'ilks(bytes32)(uint256,uint256,uint256,uint256,uint256)' "$ilk" --rpc-url $R | sed -n 2p | cut -d' ' -f1)
if [ "$aave" = 0x0000000000000000000000000000000000000000 ] || [ "$sky" = 0 ]; then
  ask 0x02b7c2608a39f15a0975eD9a7Ecc4F6BD572C530 "Aave and Sky on Sepolia"
  if [ "$aave" = 0x0000000000000000000000000000000000000000 ]; then
    GAS=300000 send "Aave: let the listing run once" $ACL 'addPoolAdmin(address)' "$(at sepolia AaveListing)"
    GAS=30000000 send "Aave: list both coins" "$(at sepolia AaveListing)" 'execute()'
  fi
  if [ "$sky" = 0 ]; then
    GAS=300000 send "Sky: let the setup run once" $VAT 'rely(address)' "$(at sepolia SkyPsmSetup)"
    GAS=10000000 send "Sky: take our USDC" "$(at sepolia SkyPsmSetup)" 'run()'
  fi
  unset PK
fi
echo "Done."
