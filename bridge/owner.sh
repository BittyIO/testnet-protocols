#!/usr/bin/env bash
# The steps only the owner keys may do, for Bitty's testnets to run on its own coins. Asks for each key
# (hidden) and never prints one. Safe to run again: what is done already is skipped.
#   1. Sepolia's Aave and Sky take the coins: the key they were deployed with (0x02b7…C530).
#   2. The guards on Sepolia and Base Sepolia: the governance deployer (0x12EE…9823).
set -euo pipefail
cd "$(dirname "$0")"
[ -x ../.tools/foundry-1.10.1/cast ] || ../setup.sh tools
export PATH="$PWD/../.tools/foundry-1.10.1:$PATH"
R=https://ethereum-sepolia-rpc.publicnode.com
ACL=0x8415537EaDDA1aAAf6443729fCac736E28514c78
DATA=0xf5f40b9943ebd5281B23a0F873d06D9E030520be
VAT=0x55AF406Cf7C4e259a44C231B68F5fB8B385cb663
GUARD=0x000000000F5fcD35885BfE4c700042cE7cb39554
TUSDC=0xEDa57f3871A2B416dcd2fCF1aE165B5216B715f7
at() { sed -n "s/.*\"$2\": \"\(0x[0-9a-fA-F]*\)\".*/\1/p" "deployments/$1.json"; }
ask() { # <address> <what>
  read -r -s -p "Private key of $1 ($2): " PK; echo; export PK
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
    GAS=12000000 send "Aave: list both coins" "$(at sepolia AaveListing)" 'execute()'
  fi
  if [ "$sky" = 0 ]; then
    GAS=300000 send "Sky: let the setup run once" $VAT 'rely(address)' "$(at sepolia SkyPsmSetup)"
    GAS=3000000 send "Sky: take our USDC" "$(at sepolia SkyPsmSetup)" 'run()'
  fi
  unset PK
fi

want=$(at sepolia AcrossAdapter)
wantBase=$(at base-sepolia AcrossAdapter)
is() { cast call $GUARD 'isProtocolRegistered(address)(bool)' "$1" --rpc-url "$2"; }
doS=$(is "$want" $R); doB=$(is "$wantBase" https://base-sepolia-rpc.publicnode.com)
if [ "$doS" = false ] || [ "$doB" = false ]; then
  ask 0x12EE2de7BF086388B1D560eb95e7191Edfab9823 "the guards"
  here=$PWD; tl=tools/timelock.sh
  state() { $tl batch-status "$1" "$here/deployments/$1.batch" | sed 's/^op [^:]*: //'; }
  todo=(); [ "$doS" = true ] || todo+=(sepolia); [ "$doB" = true ] || todo+=(base-sepolia)
  for n in "${todo[@]}"; do [ "$(state "$n")" != unset ] || $tl batch-schedule "$n" "$here/deployments/$n.batch"; done
  echo "Waiting out the guards' one-minute delay..."
  for n in "${todo[@]}"; do
    for _ in $(seq 40); do [ "$(state "$n")" = ready ] && break; sleep 5; done
    $tl batch-execute "$n" "$here/deployments/$n.batch"
  done
  unset PK
fi
echo "Done."
