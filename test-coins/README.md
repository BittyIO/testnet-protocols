# Bitty test coins

tUSDC ("Test USDC") and tUSDT ("Test USDT"): 6 decimals, only the owner mints. Worth nothing.

| | Address (Sepolia and Base Sepolia) |
|---|---|
| tUSDC | `0xEDa57f3871A2B416dcd2fCF1aE165B5216B715f7` |
| tUSDT | `0x7ddbc19aBF92078322eBEc304F470fe150436558` |

Owner: the test wallet `0xc634Db736e154956f3aFAda1F5d5961461A8648B` (web `TESTNET_POOL_PRIVATE_KEY`).
Deployed 2026-12-24 with salt 0 through the CREATE2 deployer `0x4e59b44847b379578588920cA78FbF26c0B4956C`.

Pools (Uniswap v4, 0.01%, Sepolia only) and handing out: web `src/lib/testnet-pools.ts`, `src/app/api/testnet/coins`.

Test: `../.tools/foundry-1.10.1/forge test`

## In the guards

Done by `../bridge/owner-guard.sh` for both testnets (category 13: stablecoin, tradeable, and accepted by the bridge).
