# Bitty testnet protocols

What Bitty's testnets (Ethereum Sepolia and Base Sepolia) run on: test coins, a bridge, and our own deployments of
Aave, Sky and Lido, so the smart wallet can be tested without depending on anybody else's test money. Worth nothing.

| Folder | What |
|---|---|
| `test-coins` | The test dollars, shown as USDC and USDT in the apps |
| `bridge` | Our bridge between the two testnets, the adapters for it and for Sky, and `owner.sh` |
| `aave`, `sky`, `lido` | Deployments of the real protocols on Sepolia, and their addresses |
| `lib/protocol-store` | Bitty's adapters, as a submodule |

## Turning the protocols on (owner keys)

    git clone https://github.com/BittyIO/testnet-protocols && cd testnet-protocols
    bridge/owner.sh

It downloads the right Foundry into `.tools` and asks for two private keys, one after the other, without showing or
keeping them. It can be run again: what is done is skipped. Needs macOS or Linux, and no submodules.

## Building

    ./setup.sh          # Foundry 1.10.1, the submodules, viem (needs Node 22.18 or newer)
    cd bridge && ../.tools/foundry-1.10.1/forge build

`./setup.sh lido` also gets Lido's own repo with our tooling changes (`lido/lido-core`), about 1 GB.

Keys are never written down here: scripts read them from a hidden prompt or from `~/.bitty`.
