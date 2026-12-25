#!/usr/bin/env bash
# On the Mac with the guard key (0x12EE...9823): the guards of Sepolia and Base Sepolia take Bitty's test
# coins, the stand-ins for the mainnets' tokens and stocks, and the protocols for them. It asks for the key without
# showing it. Or takes it from $PK: PK=$PK bridge/owner-guard.sh Takes about five minutes.
# Run again after a failure: what is done is skipped.
set -euo pipefail
cd "$(dirname "$0")"
[ -x ../.tools/foundry-1.10.1/cast ] || ../setup.sh tools
export PATH="$PWD/../.tools/foundry-1.10.1:$PATH"
ask() { # <address> <what>
  [ -n "${PK:-}" ] || { read -r -s -p "Private key of $1 ($2): " PK; echo; }
  export PK
  local got; got=$(cast wallet address --private-key "$PK" 2>/dev/null || true)
  [ "$(tr A-Z a-z <<<"$got")" = "$(tr A-Z a-z <<<"$1")" ] || { echo "That is not the key of $1." >&2; exit 1; }
}

tl=tools/timelock.sh
state() { $tl batch-status "$1" "$2" | sed 's/^op [^:]*: //'; }
# The bridge and Earn first, then the market's tokens, CoW Swap and Base Sepolia's Aave, Sky and Lido: a file each, one operation of the timelock.
todo=()
for f in "$PWD"/deployments/*.batch "$PWD"/../market/deployments/*.batch "$PWD"/../cow/deployments/*.batch "$PWD"/../aave/deployments/*.batch "$PWD"/../sky-base/deployments/*.batch "$PWD"/../lido-base/deployments/*.batch; do
  n=$(basename "$f" .batch); n=${n%-[0-9]*}
  [ "$(state "$n" "$f")" = done ] || todo+=("$n|$f")
done
if [ ${#todo[@]} -gt 0 ]; then
  ask 0x12EE2de7BF086388B1D560eb95e7191Edfab9823 "the guards"
  for x in "${todo[@]}"; do [ "$(state "${x%%|*}" "${x#*|}")" != unset ] || $tl batch-schedule "${x%%|*}" "${x#*|}"; done
  echo "Waiting out the guards' one-minute delay..."
  for x in "${todo[@]}"; do
    for _ in $(seq 40); do [ "$(state "${x%%|*}" "${x#*|}")" = ready ] && break; sleep 5; done
    $tl batch-execute "${x%%|*}" "${x#*|}"
  done
  unset PK
fi
echo "Done."
