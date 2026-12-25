// Sky as Base has it, on Base Sepolia, from the test wallet: USDS and sUSDS as plain tokens, Spark's PSM3 between
// them and our test USDC, and our adapter. Puts money in the PSM3, which pays the interest out of it, and writes
// deployments/base-sepolia.json and .batch (the guard's call). Run again, it goes on from what is there.
//   node --no-warnings tools/deploy.mts        (RPC_URL, BOOK_DIR to rehearse on a fork)
import {readFileSync, writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
const req = createRequire(new URL('../../bridge/package.json', import.meta.url));
const {concat, createPublicClient, createWalletClient, encodeDeployData, encodeFunctionData, getCreate2Address, http, parseAbi, zeroHash} = req('viem');
const {privateKeyToAccount} = req('viem/accounts');
const {baseSepolia} = req('viem/chains');

const net = 'base-sepolia', chain = baseSepolia;
const CREATE2 = '0x4e59b44847b379578588920cA78FbF26c0B4956C';
const url = process.env.RPC_URL ?? 'https://base-sepolia-rpc.publicnode.com';
const account = privateKeyToAccount(readFileSync(`${process.env.HOME}/.bitty/testnet-pool.key`, 'utf8').trim());
const c = createPublicClient({chain, transport: http(url, {timeout: 30_000}), pollingInterval: 2000});
const w = createWalletClient({chain, transport: http(url, {timeout: 30_000}), account});
if ((await c.getChainId()) !== chain.id) throw new Error('wrong chain');
const art = (p: string) => JSON.parse(readFileSync(new URL(`../out/${p}`, import.meta.url), 'utf8'));
const send = async (what: string, tx: any) => {
  const gas = ((await c.estimateGas({account, ...tx})) * 13n) / 10n;
  const hash = await w.sendTransaction({...tx, gas});
  const r = await c.waitForTransactionReceipt({hash, timeout: 180_000});
  if (r.status !== 'success') throw new Error(`${what} reverted: ${hash}`);
  console.log(what, hash);
};
const book: Record<string, string> = {};
const deploy = async (name: string, path: string, args: unknown[]) => {
  const a = art(path);
  const bytecode = encodeDeployData({abi: a.abi, bytecode: a.bytecode.object, args});
  book[name] = getCreate2Address({from: CREATE2, salt: zeroHash, bytecode});
  if (!(await c.getCode({address: book[name]}))) await send(name, {to: CREATE2, data: concat([zeroHash, bytecode])});
  return book[name];
};
const read = (address: string, sig: string, args: unknown[] = []) => {
  const abi = parseAbi([sig]);
  return c.readContract({address, abi, functionName: abi[0].name, args}) as Promise<any>;
};
const call = (what: string, to: string, sig: string, args: unknown[]) => {
  const abi = parseAbi([sig]);
  return send(what, {to, data: encodeFunctionData({abi, functionName: abi[0].name, args})});
};

const USDC = '0xEDa57f3871A2B416dcd2fCF1aE165B5216B715f7';
const me = account.address;
const usds = await deploy('USDS', 'SkyTestToken.sol/SkyTestToken.json', ['USDS Stablecoin', 'USDS', me]);
const susds = await deploy('sUSDS', 'SkyTestToken.sol/SkyTestToken.json', ['Savings USDS', 'sUSDS', me]);
// 5% a year, what Sepolia's pays, from 2026-12-25.
const rate = await deploy('Rate', 'TestRate.sol/TestRate.json', [1000000001547125957863212448n, 1798156800n]);
const psm = await deploy('PSM3', 'PSM3.sol/PSM3.json', [me, USDC, usds, susds, rate]);
await deploy('SkyAdapter', '../../bridge/out/SkyV1EvmProtocol.sol/SkyV1EvmProtocol.json', [USDC, susds, psm]);

for (const [name, token, amount] of [['USDC', USDC, 1_000_000_000000n], ['sUSDS', susds, 1_000_000n * 10n ** 18n]] as const) {
  if ((await read(token, 'function balanceOf(address) view returns (uint256)', [psm])) >= amount / 10n) continue;
  await call(`${name}: mint`, token, 'function mint(address,uint256)', [me, amount]);
  await call(`${name}: approve`, token, 'function approve(address,uint256)', [psm, amount]);
  await call(`${name}: into the PSM3`, psm, 'function deposit(address,address,uint256)', [token, me, amount]);
}

const dir = process.env.BOOK_DIR ?? new URL('../deployments', import.meta.url).pathname;
writeFileSync(`${dir}/${net}.json`, JSON.stringify(book, null, 2) + '\n');
const abi = parseAbi(['function addProtocols(address[],uint8[])']);
writeFileSync(`${dir}/${net}.batch`, `# Sky\nguard ${encodeFunctionData({abi, functionName: 'addProtocols', args: [[book.SkyAdapter], [1]]})}\n`);
console.log(book);
