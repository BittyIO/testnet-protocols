#!/usr/bin/env bash
# Gets what building and deploying need. `bridge/owner.sh` needs only the first line of it.
#
#   ./setup.sh tools   Foundry 1.10.1 into .tools (Sepolia's gas rules need it), nothing installed globally
#   ./setup.sh         the tools, the libraries, and viem
#   ./setup.sh lido    the same and Lido's own repo with our tooling changes (about 1 GB)
set -euo pipefail
cd "$(dirname "$0")"
V=1.10.1
T=.tools/foundry-$V
if [ ! -x $T/cast ]; then
  case "$(uname -s)-$(uname -m)" in
    Darwin-arm64) p=darwin_arm64 ;; Darwin-x86_64) p=darwin_amd64 ;;
    Linux-x86_64) p=linux_amd64 ;; Linux-aarch64) p=linux_arm64 ;;
    *) echo "no Foundry build for this machine" >&2; exit 1 ;;
  esac
  url=https://github.com/foundry-rs/foundry/releases/download/v$V/foundry_v${V}_$p
  tmp=$(mktemp -d)
  echo "Downloading Foundry $V"
  curl -fsSL "$url.tar.gz" -o "$tmp/f.tar.gz"
  want=$(curl -fsSL "$url.sha256" | grep -oE '[0-9a-f]{64}' | head -1)
  got=$(shasum -a 256 "$tmp/f.tar.gz" | cut -d' ' -f1)
  [ -n "$want" ] && [ "$want" = "$got" ] || { echo "the download does not match its checksum" >&2; exit 1; }
  mkdir -p $T; tar -xzf "$tmp/f.tar.gz" -C $T
  rm -rf "$tmp"
fi
$T/cast --version | head -1
[ "${1:-}" = tools ] && exit 0

git submodule update --init lib/protocol-store sky/lib aave/lib/aave-v3-origin
git -C lib/protocol-store submodule update --init
git -C sky/lib/openzeppelin-contracts-upgradeable submodule update --init lib/openzeppelin-contracts
git -C aave/lib/aave-v3-origin submodule update --init --recursive
npm install --no-fund --no-audit --prefix bridge

if [ "${1:-}" = lido ]; then
  git submodule update --init lido-core
  if [ ! -d lido-core/scripts/bitty ]; then
    git -C lido-core apply ../lido/lido-core/tooling.patch
    cp -R lido/lido-core/scripts/bitty lido-core/scripts/
    cp lido/deployments/sepolia.json lido-core/deployed-sepolia-bitty.json
  fi
  (cd lido-core && npx -y @yarnpkg/cli-dist@4.9.2 install)
fi
echo "Ready."
