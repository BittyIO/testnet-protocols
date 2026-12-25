# Bitty testnet protocols

What Bitty's testnets (Ethereum Sepolia and Base Sepolia) run on: test coins, a bridge, and our own deployments of
Aave, Sky and Lido, so the smart wallet can be tested without depending on anybody else's test money. Worth nothing.

| Folder | What |
|---|---|
| `test-coins` | The test dollars, shown as USDC and USDT in the apps |
| `market` | Stand-ins for the mainnets' crypto, stocks and funds, with their pools and prices |
| `bridge` | Our bridge between the two testnets, the adapters for it and for Sky, and the owner scripts |
| `cow` | Our own CoW Swap for limit and TWAP orders, on both testnets |
| `aave`, `sky`, `lido` | Deployments of the real protocols on Sepolia, and Aave on Base Sepolia too, and their addresses |
| `sky-base` | Sky on Base Sepolia, as Base has it: Spark's PSM3 between plain USDS and sUSDS tokens and our USDC |
| `lido-base` | A stand-in for Lido on Base Sepolia, not Lido's code: 3% a year from spare ETH, withdrawals ready in five minutes |
| `lib/protocol-store` | Bitty's adapters, as a submodule |

## Turning the protocols on (owner keys)

    git clone https://github.com/BittyIO/testnet-protocols && cd testnet-protocols
    bridge/owner-protocols.sh   # with the protocol owner's key
    bridge/owner-guard.sh       # with the guard owner's key

Two scripts for two keys, on two machines if you like, in any order. Each downloads the right Foundry into `.tools`
and asks for its private key, without showing or keeping it. If the key is in `$PK` already: `PK=$PK bridge/owner-guard.sh`. They can be run again: what is done is skipped. Needs macOS or Linux, and no submodules.

## Building

    ./setup.sh          # Foundry 1.10.1, the submodules, viem (needs Node 22.18 or newer)
    cd bridge && ../.tools/foundry-1.10.1/forge build

`./setup.sh lido` also gets Lido's own repo with our tooling changes (`lido/lido-core`), about 1 GB.

Keys are never written down here: scripts read them from a hidden prompt or from `~/.bitty`.
