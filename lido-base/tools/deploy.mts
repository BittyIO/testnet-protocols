// A stand-in for Lido on Base Sepolia, from the test wallet: the withdrawal queue with its stETH, spare ETH for the
// interest, and our Lido adapter. Writes deployments/base-sepolia.json and .batch (the guard's call). Run again, it
// goes on from what is there.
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

const WETH = '0x4200000000000000000000000000000000000006';
// Through the CREATE2 deployer, which passes the seed on.
const q = art('TestWithdrawalQueue.sol/TestWithdrawalQueue.json');
const code = encodeDeployData({abi: q.abi, bytecode: q.bytecode.object, args: []});
const queue = (book.WithdrawalQueue = getCreate2Address({from: CREATE2, salt: zeroHash, bytecode: code}));
if (!(await c.getCode({address: queue}))) await send('WithdrawalQueue', {to: CREATE2, data: concat([zeroHash, code]), value: 10n ** 14n});
const steth = (book.stETH = await read(queue, 'function STETH() view returns (address)'));
await deploy('LidoAdapter', '../../bridge/out/LidoV2Protocol.sol/LidoV2Protocol.json', [steth, queue, WETH]);

// The spare the interest is paid from: at 3%, a year of it for 0.17 ETH staked.
const spare = (await c.getBalance({address: steth})) - (await read(steth, 'function getTotalPooledEther() view returns (uint256)'));
if (spare < 10n ** 15n) await send('spare ETH', {to: steth, value: 5n * 10n ** 15n});

const dir = process.env.BOOK_DIR ?? new URL('../deployments', import.meta.url).pathname;
writeFileSync(`${dir}/${net}.json`, JSON.stringify(book, null, 2) + '\n');
const abi = parseAbi(['function addProtocols(address[],uint8[])']);
writeFileSync(`${dir}/${net}.batch`, `# Lido\nguard ${encodeFunctionData({abi, functionName: 'addProtocols', args: [[book.LidoAdapter], [1]]})}\n`);
console.log(book);
