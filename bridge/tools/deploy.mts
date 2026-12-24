// Deploys what the test coins need on Sepolia and Base Sepolia, from the test wallet, and writes the
// addresses to deployments/<net>.json. Run again, it goes on from what is there.
//   node --no-warnings tools/deploy.mts sepolia|base-sepolia        (RPC_URL, BOOK_DIR to rehearse on a fork)
import {existsSync, readFileSync, writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
const req = createRequire(import.meta.url);
const {createPublicClient, createWalletClient, http, parseAbi, parseEther, zeroAddress, zeroHash, stringToHex} = req('viem');
const {privateKeyToAccount} = req('viem/accounts');
const {sepolia, baseSepolia} = req('viem/chains');

const net = process.argv[2];
const chain = net === 'sepolia' ? sepolia : net === 'base-sepolia' ? baseSepolia : null;
if (!chain) throw new Error('sepolia or base-sepolia');
const TUSDC = '0xEDa57f3871A2B416dcd2fCF1aE165B5216B715f7', TUSDT = '0x7ddbc19aBF92078322eBEc304F470fe150436558';
const WETH = {[sepolia.id]: '0x7b79995e5f793A07Bc00c21412e50Ecae098E7f9', [baseSepolia.id]: '0x4200000000000000000000000000000000000006'};
const GUARD = '0x000000000F5fcD35885BfE4c700042cE7cb39554';
const other = chain.id === sepolia.id ? baseSepolia.id : sepolia.id;
const url = process.env.RPC_URL ?? (net === 'sepolia' ? 'https://ethereum-sepolia-rpc.publicnode.com' : 'https://base-sepolia-rpc.publicnode.com');
const account = privateKeyToAccount(readFileSync(`${process.env.HOME}/.bitty/testnet-pool.key`, 'utf8').trim());
const c = createPublicClient({chain, transport: http(url, {timeout: 30_000}), pollingInterval: 2000});
const w = createWalletClient({chain, transport: http(url, {timeout: 30_000}), account});
if ((await c.getChainId()) !== chain.id) throw new Error('wrong chain');

const file = `${process.env.BOOK_DIR ?? new URL('../deployments', import.meta.url).pathname}/${net}.json`;
const book = existsSync(file) ? JSON.parse(readFileSync(file, 'utf8')) : {};
const done = async (hash: string, what: string) => {
  const r = await c.waitForTransactionReceipt({hash, timeout: 180_000});
  if (r.status !== 'success') throw new Error(`${what} reverted: ${hash}`);
  console.log(what, hash);
  return r;
};
const art = (p: string) => JSON.parse(readFileSync(new URL(`../${p}`, import.meta.url), 'utf8'));
const deploy = async (name: string, path: string, args: unknown[]) => {
  if (book[name]) return book[name];
  const a = art(path);
  const r = await done(await w.deployContract({abi: a.abi, bytecode: a.bytecode.object, args}), name);
  book[name] = r.contractAddress;
  writeFileSync(file, JSON.stringify(book, null, 2) + '\n');
  return book[name];
};
const send = async (what: string, address: string, sig: string, fn: string, args: unknown[], value?: bigint) =>
  done(await w.writeContract({address, abi: parseAbi([sig]), functionName: fn, args, value}), what);
const read = (address: string, sig: string, fn: string, args: unknown[] = []) => c.readContract({address, abi: parseAbi([sig]), functionName: fn, args}) as Promise<any>;
const MINT = 'function mint(address to, uint256 amount)';
const BAL = 'function balanceOf(address) view returns (uint256)';
const M = 10n ** 12n; // a million coins

// The bridge pool, its two-way routes, its money, and the adapter that uses it.
const pool = await deploy('BridgePool', 'out/TestBridgePool.sol/TestBridgePool.json', [WETH[chain.id], account.address]);
for (const [from, to] of [[TUSDC, TUSDC], [TUSDT, TUSDT], [WETH[chain.id], WETH[other]]])
  if ((await read(pool, 'function routes(address,uint256) view returns (address)', 'routes', [from, BigInt(other)])) === zeroAddress)
    await send(`route ${from}`, pool, 'function setRoute(address,uint256,address)', 'setRoute', [from, BigInt(other), to]);
for (const coin of [TUSDC, TUSDT])
  if ((await read(coin, BAL, 'balanceOf', [pool])) < M) await send('coins for the pool', coin, MINT, 'mint', [pool, 10n * M]);
const eth = parseEther(process.env.POOL_ETH ?? '0');
const has = await read(WETH[chain.id], BAL, 'balanceOf', [pool]);
if (has < eth) {
  await send('wrap ETH', WETH[chain.id], 'function deposit() payable', 'deposit', [], eth - has);
  await send('ETH for the pool', WETH[chain.id], 'function transfer(address,uint256) returns (bool)', 'transfer', [pool, eth - has]);
}
await deploy('AcrossAdapter', 'out/AcrossBridgeProtocol.sol/AcrossBridgeProtocol.json', [pool, GUARD, zeroAddress, zeroHash]);

if (net === 'sepolia') {
  // Sky: a second PSM, for tUSDC, on the same USDS and sUSDS.
  const sky = art('../sky/deployments/sky-sepolia.json');
  const pocket = await deploy('SkyPocket', '../sky/out/Pocket.sol/Pocket.json', []);
  const ilk = stringToHex('LITE-PSM-TUSDC-A', {size: 32});
  const psm = await deploy('SkyPsm', '../sky/out/DssLitePsm.sol/DssLitePsm.json', [ilk, TUSDC, sky.UsdsJoin, pocket]);
  if ((await read(TUSDC, 'function allowance(address,address) view returns (uint256)', 'allowance', [pocket, psm])) === 0n)
    await send('pocket allows the PSM', pocket, 'function hope(address,address)', 'hope', [TUSDC, psm]);
  if ((await read(psm, 'function vow() view returns (address)', 'vow')) === zeroAddress)
    await send('PSM vow', psm, 'function file(bytes32,address)', 'file', [stringToHex('vow', {size: 32}), sky.Vow]);
  if ((await read(psm, 'function buf() view returns (uint256)', 'buf')) === 0n)
    await send('PSM buffer', psm, 'function file(bytes32,uint256)', 'file', [stringToHex('buf', {size: 32}), 10n ** 27n]);
  // So that whoever staked Circle's USDC can take tUSDC out.
  if ((await read(TUSDC, BAL, 'balanceOf', [pocket])) < M) await send('coins for Sky', TUSDC, MINT, 'mint', [pocket, 10n * M]);
  await deploy('SkyPsmSetup', 'out/SkyPsmSetup.sol/SkyPsmSetup.json', [sky.Vat, psm]);
  await deploy('SkyAdapter', 'out/SkyV1Protocol.sol/SkyV1Protocol.json', [TUSDC, sky.USDS, sky.sUSDS, psm]);
  // Aave: a $1 feed for each coin and the listing.
  const aave = art('../aave/deployments/sepolia.json');
  const feed = '../aave/out/MockAggregator.sol/MockAggregator.json';
  const f1 = await deploy('AaveFeed_tUSDC', feed, [100_000_000n]);
  const f2 = await deploy('AaveFeed_tUSDT', feed, [100_000_000n]);
  await deploy('AaveListing', '../aave/out/BittySepoliaTestCoinListing.sol/BittySepoliaTestCoinListing.json', [aave.ConfigEngine, aave.ACLManager, f1, f2]);
}
console.log(book);
