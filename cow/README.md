# Our own CoW Swap

CoW Protocol's settlement contracts, unchanged, on Sepolia and Base Sepolia at the same addresses
(`deployments/*.json`), so that limit and TWAP orders can be tested with our test coins, which CoW's real solvers do
not trade.

- `src/gpv2`: CoW's contracts, from github.com/cowprotocol/contracts at 52941c8 (LGPL-3.0, see its LICENSE).
- `src/bitty/CoWSwapV1Protocol.sol`: Bitty's adapter, copied from `lib/protocol-store` by `sync-adapter.sh`.
- `src/bitty/TestFiller.sol`: swaps over the test market's Uniswap v4 pools for a settlement. No owner, holds nothing.

The web server keeps the order book and is the one solver (`src/app/api/testnet/cow`): it fills an order when the pools
give its price after the partner fee, right after it is placed or within about a minute of the price getting there.

    ../.tools/foundry-1.10.1/forge build && FOUNDRY_PROFILE=gpv2 ../.tools/foundry-1.10.1/forge build
    ../.tools/foundry-1.10.1/forge test                 # against the real pools: COW_NET=base-sepolia for the other
    node tools/deploy.mts sepolia|base-sepolia          # the test wallet; goes on from what is there

`deployments/*.batch` are the guard's calls, run by `../bridge/owner-guard.sh`.
