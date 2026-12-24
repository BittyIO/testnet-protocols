# Bitty's testnets on Bitty's own coins (2026-12-25)

tUSDC and tUSDT (../test-coins), called USDC and USDT in the apps, for trades, Earn and bridging on Sepolia and
Base Sepolia. Addresses: `deployments/*.json`.

- **Bridge**: `TestBridgePool` on each chain stands in for Across's SpokePool. Web `src/lib/testnet-bridge.ts` pays
  the deposits out every minute from the test wallet (its owner). Money in it can be taken out with `withdraw`.
- **Adapters**: protocol-store's Sky and Across as version 1.3.1 (`sync-adapters.sh`), since a wallet that has one
  can only move to a higher version. A real 1.3.1 later needs a higher number on the testnets.
- **Sky**: a second PSM for tUSDC on the same USDS and sUSDS. **Aave**: both coins listed on ../aave.

Build: `../.tools/foundry-1.10.1/forge build`. Deploy (test wallet): `node tools/deploy.mts sepolia|base-sepolia`.
Guard calls: `node tools/batches.mts`. Owner keys: `./owner-protocols.sh`, `./owner-guard.sh`.
