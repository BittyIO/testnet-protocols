# The test market

Stand-ins on Sepolia and Base Sepolia for the crypto, stocks and funds of the mainnets (`tokens.json`), at the same
addresses on both. Worth nothing.

`TestMarket` makes the tokens, holds the money of a real Uniswap v4 pool for each (0.01%, against our test USDC), and
keeps the prices: its owner reports the real ones and it trades each pool to its own. Each token is its own price feed,
which is what the guard values it by. The web server reports the prices every half hour, and for whatever is about to
be traded (`src/lib/testnet-market.ts`).

The apps offer WBTC on Sepolia only, and cbBTC, cbHYPE and cbZEC on Base Sepolia only.

On Base Sepolia it also holds the ETH and USDT pools, and the Uniswap adapter is ours. On Sepolia those two pools are
the web's own (`src/lib/testnet-pools.ts`).

    ../.tools/foundry-1.10.1/forge test                  # against each testnet's real Uniswap: MARKET_NET=base-sepolia
    node tools/deploy.mts sepolia|base-sepolia           # the test wallet; goes on from what is there
    node tools/batches.mts                               # the guard's calls, for ../bridge/owner-guard.sh

A new token: add it to `tokens.json`, deploy, write the batches to a new file, run the guard script, and add it to the
web's `TEST_MARKET_ASSETS`.
