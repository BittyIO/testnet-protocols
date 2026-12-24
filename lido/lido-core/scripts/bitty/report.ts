// Bitty: one accounting-oracle report, sent by the deployer as the single oracle member (quorum 1;
// see activate.ts). This is the step a real Lido gets from its oracle committee, and without it
// withdrawal requests never finalize and stETH never rebases.
//
//   NETWORK_STATE_FILE=deployed-sepolia-bitty.json hardhat --network sepolia run scripts/bitty/report.ts
//
// It follows lib/protocol/helpers/accounting.ts `report()`, which impersonates the members and so
// only works on a fork. Our Lido has no validators, so the consensus-layer balance stays what Lido
// already accounts for; the yield is whatever ETH was sent to the execution-layer rewards vault
// since the last report (Lido caps how much of it one report may add; the rest waits for the next).
// It reports once per frame (~19 minutes) and waits for the next frame if this one is already done.
import { ethers, network } from "hardhat";

import {
  Accounting,
  AccountingOracle,
  Burner,
  HashConsensus,
  Lido,
  OracleReportSanityChecker,
  StakingRouter,
  WithdrawalQueueERC721,
} from "typechain-types";

import { calcReportDataHash, getReportDataItems } from "lib/protocol/helpers/accounting";
import { loadContract } from "lib/contract";
import { getAddress, log, readNetworkState, Sk } from "lib";

const SHARE_RATE_PRECISION = 10n ** 27n;
const ONE_GWEI = 10n ** 9n;
const ZERO_BYTES32 = "0x" + "00".repeat(32);
const EXTRA_DATA_FORMAT_EMPTY = 0n;
const isFork = network.name === "local" || network.name === "hardhat";

const now = async () => BigInt((await ethers.provider.getBlock("latest"))!.timestamp);

async function sleepUntil(timestamp: bigint) {
  if (isFork) {
    const t = await now();
    if (timestamp > t) await ethers.provider.send("evm_increaseTime", [Number(timestamp - t)]);
    await ethers.provider.send("evm_mine", []);
    return;
  }
  for (let left = timestamp - (await now()); left > 0n; left = timestamp - (await now())) {
    log(`waiting ${left}s for the next oracle frame`);
    await new Promise((r) => setTimeout(r, left > 60n ? 60_000 : 12_000));
  }
}

export async function main() {
  const state = readNetworkState();
  const signer = await ethers.provider.getSigner();

  const lido = await loadContract<Lido>("Lido", getAddress(Sk.appLido, state));
  const wq = await loadContract<WithdrawalQueueERC721>("WithdrawalQueueERC721", getAddress(Sk.withdrawalQueueERC721, state));
  const ao = await loadContract<AccountingOracle>("AccountingOracle", getAddress(Sk.accountingOracle, state));
  const hc = await loadContract<HashConsensus>("HashConsensus", getAddress(Sk.hashConsensusForAccountingOracle, state));
  const accounting = await loadContract<Accounting>("Accounting", getAddress(Sk.accounting, state));
  const checker = await loadContract<OracleReportSanityChecker>(
    "OracleReportSanityChecker",
    getAddress(Sk.oracleReportSanityChecker, state),
  );
  const router = await loadContract<StakingRouter>("StakingRouter", getAddress(Sk.stakingRouter, state));
  const burner = await loadContract<Burner>("Burner", getAddress(Sk.burner, state));
  const elRewardsVault = getAddress(Sk.executionLayerRewardsVault, state);
  const withdrawalVault = getAddress(Sk.withdrawalVault, state);

  if (!(await hc.getIsMember(signer.address))) throw new Error(`${signer.address} is not an oracle member; run activate first`);

  const { slotsPerEpoch, secondsPerSlot, genesisTime } = await hc.getChainConfig();
  const { epochsPerFrame } = await hc.getFrameConfig();
  const slotTime = (slot: bigint) => genesisTime + slot * secondsPerSlot;

  let { refSlot } = await hc.getCurrentFrame();
  if (refSlot <= (await ao.getLastProcessingRefSlot())) {
    const next = refSlot + slotsPerEpoch * epochsPerFrame;
    // A couple of slots past the frame start, so the new frame is current on every node.
    await sleepUntil(slotTime(next) + 2n * secondsPerSlot);
    ({ refSlot } = await hc.getCurrentFrame());
  }
  log(`Reporting for ref slot ${refSlot} (${new Date(Number(slotTime(refSlot)) * 1000).toISOString()})`);

  const stats = await lido.getBalanceStats();
  const withdrawalVaultBalance = await ethers.provider.getBalance(withdrawalVault);
  const elRewardsVaultBalance = await ethers.provider.getBalance(elRewardsVault);
  const freshWithdrawals = withdrawalVaultBalance - (await checker.lastVaultBalanceAfterTransfer());
  const clBalance =
    stats.clValidatorsBalanceAtLastReport +
    stats.clPendingBalanceAtLastReport +
    stats.depositedForCurrentReport -
    freshWithdrawals;
  const clValidatorsBalanceGwei = clBalance / ONE_GWEI;
  const [coverShares, nonCoverShares] = await burner.getSharesRequestedToBurn();
  const sharesRequestedToBurn = coverShares + nonCoverShares;

  // The share rate the report will produce, which the withdrawal queue needs to price finalization.
  const sim = await accounting.simulateOracleReport({
    timestamp: slotTime(refSlot),
    timeElapsed: 86_400n,
    clValidatorsBalance: clValidatorsBalanceGwei * ONE_GWEI,
    clPendingBalance: 0n,
    withdrawalVaultBalance,
    elRewardsVaultBalance,
    sharesRequestedToBurn,
    withdrawalFinalizationBatches: [],
    simulatedShareRate: SHARE_RATE_PRECISION,
  });
  const simulatedShareRate =
    sim.postTotalShares === 0n ? 0n : (sim.postTotalPooledEther * SHARE_RATE_PRECISION) / sim.postTotalShares;

  const { requestTimestampMargin } = await checker.getOracleReportLimits();
  const available = sim.withdrawalsVaultTransfer + sim.elRewardsVaultTransfer + (await lido.getWithdrawalsReserve());
  const withdrawalFinalizationBatches: bigint[] = [];
  if (available > 0n && (await wq.unfinalizedStETH()) > 0n) {
    let batches = await wq.calculateFinalizationBatches(
      simulatedShareRate,
      (await now()) - requestTimestampMargin,
      1000n,
      { remainingEthBudget: available, finished: false, batches: Array(36).fill(0n), batchesLength: 0n },
    );
    while (!batches.finished) {
      batches = await wq.calculateFinalizationBatches(simulatedShareRate, (await now()) - requestTimestampMargin, 1000n, {
        remainingEthBudget: batches.remainingEthBudget,
        finished: batches.finished,
        batches: batches.batches.toArray(),
        batchesLength: batches.batchesLength,
      });
    }
    withdrawalFinalizationBatches.push(...batches.batches.toArray().filter((x: bigint) => x > 0n));
  }

  // The router wants every module, in order, with its validators' balance; ours have none.
  const stakingModuleIdsWithUpdatedBalance = [...(await router.getStakingModuleIds())];
  const validatorBalancesGweiByStakingModule = await Promise.all(
    stakingModuleIdsWithUpdatedBalance.map(async (id) => (await router.getStakingModuleStateAccounting(id))[0]),
  );

  const data = {
    consensusVersion: await ao.getConsensusVersion(),
    refSlot,
    clValidatorsBalanceGwei,
    clPendingBalanceGwei: 0n,
    stakingModuleIdsWithNewlyExitedValidators: [],
    numExitedValidatorsByStakingModule: [],
    stakingModuleIdsWithUpdatedBalance,
    validatorBalancesGweiByStakingModule,
    withdrawalVaultBalance,
    elRewardsVaultBalance,
    sharesRequestedToBurn,
    withdrawalFinalizationBatches,
    simulatedShareRate,
    isBunkerMode: (await lido.getTotalPooledEther()) > sim.postTotalPooledEther,
    vaultsDataTreeRoot: ZERO_BYTES32,
    vaultsDataTreeCid: "",
    extraDataFormat: EXTRA_DATA_FORMAT_EMPTY,
    extraDataHash: ZERO_BYTES32,
    extraDataItemsCount: 0n,
  } satisfies AccountingOracle.ReportDataStruct;

  const hash = calcReportDataHash(getReportDataItems(data));
  const rateBefore = await lido.getPooledEthByShares(10n ** 18n);

  await (await hc.connect(signer).submitReport(refSlot, hash, data.consensusVersion)).wait();
  await (await ao.connect(signer).submitReportData(data, await ao.getContractVersion())).wait();
  await (await ao.connect(signer).submitReportExtraDataEmpty()).wait();

  const rateAfter = await lido.getPooledEthByShares(10n ** 18n);
  log(`Reported. EL rewards vault had ${ethers.formatEther(elRewardsVaultBalance)} ETH`);
  log(`stETH per share: ${ethers.formatEther(rateBefore)} -> ${ethers.formatEther(rateAfter)}`);
  log(`Finalized up to request ${await wq.getLastFinalizedRequestId()} of ${await wq.getLastRequestId()}`);
}

main()
  .then(() => process.exit(0))
  .catch((e) => {
    console.error(e);
    process.exit(1);
  });
