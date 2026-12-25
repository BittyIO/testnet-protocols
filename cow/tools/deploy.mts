// Deploys CoW Protocol's contracts, our adapter for them and the filler, from the test wallet, each at the
// same address on both testnets (CREATE2). Writes deployments/<net>.json and the guard's calls to
// deployments/<net>.batch. Run again, it goes on from what is there.
//   node --no-warnings tools/deploy.mts sepolia|base-sepolia        (RPC_URL, BOOK_DIR to rehearse on a fork)
import {readFileSync, writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
const req = createRequire(new URL('../../bridge/package.json', import.meta.url));
const {concat, createPublicClient, createWalletClient, encodeDeployData, encodeFunctionData, getCreate2Address, http, parseAbi, zeroHash} = req('viem');
const {privateKeyToAccount} = req('viem/accounts');
const {sepolia, baseSepolia} = req('viem/chains');

const net = process.argv[2];
const chain = net === 'sepolia' ? sepolia : net === 'base-sepolia' ? baseSepolia : null;
if (!chain) throw new Error('sepolia or base-sepolia');
const MARKET = '0x8e11C2DB4A9D17A6F83ef3e1b966aa072E7082d1', CREATE2 = '0x4e59b44847b379578588920cA78FbF26c0B4956C';
// Balancer's, which CoW's settlement names on every chain. Ours never uses it.
const BALANCER = '0xBA12222222228d8Ba445958a75a0704d566BF2C8';
/** The adapter it replaces: CoW's own settlement, whose solvers do not trade our coins. */
const OLD = net === 'sepolia' ? ['0xDa3b72d09c2093f2d5Dd90dCEB7b73dC47f38875'] : [];
const url = process.env.RPC_URL ?? (net === 'sepolia' ? 'https://ethereum-sepolia-rpc.publicnode.com' : 'https://base-sepolia-rpc.publicnode.com');
const account = privateKeyToAccount(readFileSync(`${process.env.HOME}/.bitty/testnet-pool.key`, 'utf8').trim());
const c = createPublicClient({chain, transport: http(url, {timeout: 30_000}), pollingInterval: 2000});
const w = createWalletClient({chain, transport: http(url, {timeout: 30_000}), account});
if ((await c.getChainId()) !== chain.id) throw new Error('wrong chain');
const art = (p: string) => JSON.parse(readFileSync(new URL(`../out/${p}`, import.meta.url), 'utf8'));
const send = async (what: string, tx: any) => {
  // Sepolia's estimates come out tight.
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

const auth = await deploy('Authenticator', 'gpv2/GPv2AllowListAuthentication.sol/GPv2AllowListAuthentication.json', []);
if (BigInt(await read(auth, 'function manager() view returns (address)')) === 0n) await call('its manager', auth, 'function initializeManager(address)', [account.address]);
if ((await read(auth, 'function manager() view returns (address)')).toLowerCase() !== account.address.toLowerCase()) throw new Error('somebody else manages the authenticator');
if (!(await read(auth, 'function isSolver(address) view returns (bool)', [account.address]))) await call('the solver', auth, 'function addSolver(address)', [account.address]);
const settlement = await deploy('Settlement', 'gpv2/GPv2Settlement.sol/GPv2Settlement.json', [auth, BALANCER]);
book.VaultRelayer = await read(settlement, 'function vaultRelayer() view returns (address)');
await deploy('CoWAdapter', 'CoWSwapV1Protocol.sol/CoWSwapV1Protocol.json', [settlement, book.VaultRelayer]);
await deploy('Filler', 'TestFiller.sol/TestFiller.json', [MARKET]);

const dir = process.env.BOOK_DIR ?? new URL('../deployments', import.meta.url).pathname;
writeFileSync(`${dir}/${net}.json`, JSON.stringify(book, null, 2) + '\n');
const abi = parseAbi(['function addProtocols(address[],uint8[])', 'function deprecateProtocols(address[])']);
const calls: [string, string, unknown[]][] = [['our CoW Swap', 'addProtocols', [[book.CoWAdapter], [4]]]];
if (OLD.length) calls.push(['the one it replaces', 'deprecateProtocols', [OLD]]);
writeFileSync(`${dir}/${net}.batch`, calls.map(([what, functionName, args]) => `# ${what}\nguard ${encodeFunctionData({abi, functionName, args})}\n`).join(''));
console.log(book);
