#!/usr/bin/env bash
# On the Mac with the guard key (0x12EE...9823): the guards of Sepolia and Base Sepolia take Bitty's test
# coins and the protocols for them. It asks for the key without showing it. Takes about two minutes.
# Run again after a failure: what is done is skipped.
set -euo pipefail
cd "$(dirname "$0")"
[ -x ../.tools/foundry-1.10.1/cast ] || ../setup.sh tools
export PATH="$PWD/../.tools/foundry-1.10.1:$PATH"
R=https://ethereum-sepolia-rpc.publicnode.com
GUARD=0x000000000F5fcD35885BfE4c700042cE7cb39554
at() { sed -n "s/.*\"$2\": \"\(0x[0-9a-fA-F]*\)\".*/\1/p" "deployments/$1.json"; }
ask() { # <address> <what>
  read -r -s -p "Private key of $1 ($2): " PK; echo; export PK
  local got; got=$(cast wallet address --private-key "$PK" 2>/dev/null || true)
  [ "$(tr A-Z a-z <<<"$got")" = "$(tr A-Z a-z <<<"$1")" ] || { echo "That is not the key of $1." >&2; exit 1; }
}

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
