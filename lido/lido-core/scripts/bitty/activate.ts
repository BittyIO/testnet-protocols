// Bitty: makes the scratch-deployed Lido usable, through one real Lido DAO vote. The scratch deploy
// leaves Lido and the withdrawal queue paused, the accounting oracle without members, and every role
// with the Agent, which only a passed vote can move. The deployer holds the LDO majority
// (lido/deploy-params-sepolia.toml), so it creates the vote, supports it, waits out the vote and
// objection phases, and executes it.
//
//   NETWORK_STATE_FILE=deployed-sepolia-bitty.json hardhat --network sepolia run scripts/bitty/activate.ts
//
// After it: stETH can be minted, withdrawal requests can be made, and the deployer is the single
// oracle member (quorum 1) that scripts/bitty/report.ts reports as.
import { Interface } from "ethers";
import { ethers, network } from "hardhat";

import { encodeCallScript } from "scripts/utils/omnibus";

import { getAddress, log, readNetworkState, Sk } from "lib";

const votingAbi = new Interface([
  "function newVote(bytes _executionScript, string _metadata) returns (uint256 voteId)",
  "function vote(uint256 _voteId, bool _supports, bool _executesIfDecided_deprecated)",
  "function executeVote(uint256 _voteId)",
  "function canExecute(uint256 _voteId) view returns (bool)",
  "function votesLength() view returns (uint256)",
  "event StartVote(uint256 indexed voteId, address indexed creator, string metadata)",
]);
const forwarderAbi = new Interface(["function forward(bytes _evmScript)"]);
const pausableAbi = new Interface([
  "function resume()",
  "function isPaused() view returns (bool)",
  "function isStakingPaused() view returns (bool)",
  "function RESUME_ROLE() view returns (bytes32)",
  "function grantRole(bytes32 role, address account)",
  "function revokeRole(bytes32 role, address account)",
]);
const consensusAbi = new Interface([
  "function MANAGE_MEMBERS_AND_QUORUM_ROLE() view returns (bytes32)",
  "function grantRole(bytes32 role, address account)",
  "function revokeRole(bytes32 role, address account)",
  "function addMember(address addr, uint256 quorum)",
  "function updateInitialEpoch(uint256 initialEpoch)",
  "function getChainConfig() view returns (uint256 slotsPerEpoch, uint256 secondsPerSlot, uint256 genesisTime)",
  "function getFrameConfig() view returns (uint256 initialEpoch, uint256 epochsPerFrame, uint256 fastLaneLengthSlots)",
  "function getIsMember(address addr) view returns (bool)",
]);

// A fork has no wall clock to wait on; moving its time lets the rehearsal run the same script.
const isFork = network.name === "local" || network.name === "hardhat";

async function waitUntil(label: string, ready: () => Promise<boolean>) {
  while (!(await ready())) {
    if (isFork) {
      await ethers.provider.send("evm_increaseTime", [30]);
      await ethers.provider.send("evm_mine", []);
    } else {
      log(`waiting: ${label}`);
      await new Promise((r) => setTimeout(r, 15_000));
    }
  }
}

export async function main() {
  const state = readNetworkState();
  const signer = await ethers.provider.getSigner();
  const deployer = signer.address;

  const lido = getAddress(Sk.appLido, state);
  const agent = getAddress(Sk.appAgent, state);
  const voting = getAddress(Sk.appVoting, state);
  const tokenManager = getAddress(Sk.appTokenManager, state);
  const wq = getAddress(Sk.withdrawalQueueERC721, state);
  const hc = getAddress(Sk.hashConsensusForAccountingOracle, state);

  const read = async (to: string, iface: Interface, fn: string, args: unknown[] = []) =>
    iface.decodeFunctionResult(fn, await ethers.provider.call({ to, data: iface.encodeFunctionData(fn, args) }));

  const [wqResumeRole] = await read(wq, pausableAbi, "RESUME_ROLE");
  const [membersRole] = await read(hc, consensusAbi, "MANAGE_MEMBERS_AND_QUORUM_ROLE");
  const [slotsPerEpoch, secondsPerSlot, genesisTime] = await read(hc, consensusAbi, "getChainConfig");
  const [initialEpoch] = await read(hc, consensusAbi, "getFrameConfig");
  const isMember = (await read(hc, consensusAbi, "getIsMember", [deployer]))[0] as boolean;

  const calls: { to: string; data: string; what: string }[] = [];
  if ((await read(lido, pausableAbi, "isStakingPaused"))[0]) {
    calls.push({ to: lido, data: pausableAbi.encodeFunctionData("resume"), what: "resume Lido" });
  }
  if ((await read(wq, pausableAbi, "isPaused"))[0]) {
    calls.push(
      { to: wq, data: pausableAbi.encodeFunctionData("grantRole", [wqResumeRole, agent]), what: "WQ: grant RESUME_ROLE" },
      { to: wq, data: pausableAbi.encodeFunctionData("resume"), what: "resume the withdrawal queue" },
      { to: wq, data: pausableAbi.encodeFunctionData("revokeRole", [wqResumeRole, agent]), what: "WQ: revoke RESUME_ROLE" },
    );
  }
  if (!isMember) {
    calls.push(
      { to: hc, data: consensusAbi.encodeFunctionData("grantRole", [membersRole, agent]), what: "oracle: grant members role" },
      { to: hc, data: consensusAbi.encodeFunctionData("addMember", [deployer, 1]), what: `oracle: add ${deployer}, quorum 1` },
      { to: hc, data: consensusAbi.encodeFunctionData("revokeRole", [membersRole, agent]), what: "oracle: revoke members role" },
    );
  }
  const now = BigInt((await ethers.provider.getBlock("latest"))!.timestamp);
  const epoch = (now - genesisTime) / (slotsPerEpoch * secondsPerSlot);
  // The deploy parks the first epoch far in the future (its exact value depends on genesis time), so
  // "not yet started" is the test, not a fixed constant.
  if (initialEpoch > epoch) {
    calls.push({
      to: hc,
      data: consensusAbi.encodeFunctionData("updateInitialEpoch", [epoch]),
      what: `oracle: first epoch ${epoch}`,
    });
  }

  if (calls.length === 0) {
    log("Lido is already active; nothing to vote on.");
    return;
  }
  log("Vote items:");
  calls.forEach((c, i) => log(`  ${i + 1}. ${c.what}`));

  const agentScript = encodeCallScript(calls.map(({ to, data }) => ({ to, data })));
  const voteScript = encodeCallScript([{ to: agent, data: forwarderAbi.encodeFunctionData("forward", [agentScript]) }]);
  const newVote = votingAbi.encodeFunctionData("newVote", [voteScript, "Bitty Sepolia: activate Lido"]);
  // Only the TokenManager may create votes; it forwards for LDO holders.
  const createTx = await signer.sendTransaction({
    to: tokenManager,
    data: forwarderAbi.encodeFunctionData("forward", [encodeCallScript([{ to: voting, data: newVote }])]),
  });
  await createTx.wait();
  const voteId = ((await read(voting, votingAbi, "votesLength"))[0] as bigint) - 1n;
  log(`Created vote ${voteId} (${createTx.hash})`);

  await (await signer.sendTransaction({ to: voting, data: votingAbi.encodeFunctionData("vote", [voteId, true, false]) })).wait();
  log(`Voted for ${voteId}`);

  await waitUntil(`vote ${voteId} (5 min vote + 1 min objection)`, async () =>
    Boolean((await read(voting, votingAbi, "canExecute", [voteId]))[0]),
  );
  const execTx = await signer.sendTransaction({ to: voting, data: votingAbi.encodeFunctionData("executeVote", [voteId]) });
  await execTx.wait();
  log(`Executed vote ${voteId} (${execTx.hash})`);

  log(`Lido staking paused: ${(await read(lido, pausableAbi, "isStakingPaused"))[0]}`);
  log(`Withdrawal queue paused: ${(await read(wq, pausableAbi, "isPaused"))[0]}`);
  log(`Oracle member ${deployer}: ${(await read(hc, consensusAbi, "getIsMember", [deployer]))[0]}`);
}

main()
  .then(() => process.exit(0))
  .catch((e) => {
    console.error(e);
    process.exit(1);
  });
