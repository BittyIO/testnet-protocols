// Deploys TestMarket with every token of tokens.json, from the test wallet, and writes the addresses to
// deployments/<net>.json. Run again, it goes on from what is there.
//   node --no-warnings tools/deploy.mts sepolia|base-sepolia        (RPC_URL, BOOK_DIR to rehearse on a fork)
// On Base Sepolia, POOL_ETH is what goes into its ETH pool, and the Uniswap adapter is deployed too.
import {existsSync, readFileSync, writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
const req = createRequire(new URL('../../bridge/package.json', import.meta.url));
const {concat, createPublicClient, createWalletClient, encodeDeployData, getCreate2Address, http, parseAbi, parseEther, zeroHash} = req('viem');
const {privateKeyToAccount} = req('viem/accounts');
const {sepolia, baseSepolia} = req('viem/chains');

const net = process.argv[2];
const chain = net === 'sepolia' ? sepolia : net === 'base-sepolia' ? baseSepolia : null;
if (!chain) throw new Error('sepolia or base-sepolia');
const base = chain.id === baseSepolia.id;
const DOLLAR = '0xEDa57f3871A2B416dcd2fCF1aE165B5216B715f7', TUSDT = '0x7ddbc19aBF92078322eBEc304F470fe150436558';
const WETH = '0x4200000000000000000000000000000000000006', ETH_FEED = '0x4aDC67696bA383F43DD60A9e78F2C97Fbbfc7cb1'; // Base Sepolia's
const MANAGER = base ? '0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408' : '0xE03A1074c86CFeDd5C142C4F04F1a1536e203543';
const url = process.env.RPC_URL ?? (base ? 'https://base-sepolia-rpc.publicnode.com' : 'https://ethereum-sepolia-rpc.publicnode.com');
const account = privateKeyToAccount(readFileSync(`${process.env.HOME}/.bitty/testnet-pool.key`, 'utf8').trim());
const c = createPublicClient({chain, transport: http(url, {timeout: 30_000}), pollingInterval: 2000});
const w = createWalletClient({chain, transport: http(url, {timeout: 30_000}), account});
if ((await c.getChainId()) !== chain.id) throw new Error('wrong chain');

const file = `${process.env.BOOK_DIR ?? new URL('../deployments', import.meta.url).pathname}/${net}.json`;
const book = existsSync(file) ? JSON.parse(readFileSync(file, 'utf8')) : {};
const save = () => writeFileSync(file, JSON.stringify(book, null, 2) + '\n');
const art = (p: string) => JSON.parse(readFileSync(new URL(`../${p}`, import.meta.url), 'utf8'));
const done = async (hash: string, what: string) => {
  const r = await c.waitForTransactionReceipt({hash, timeout: 180_000});
  if (r.status !== 'success') throw new Error(`${what} reverted: ${hash}`);
  console.log(what, hash, `gas ${r.gasUsed}`);
  return r;
};
// Estimates on Sepolia are tight: half as much again.
const gasFor = async (o: object) => ((await c.estimateGas({account, ...o})) * 3n) / 2n;
const market = art('out/TestMarket.sol/TestMarket.json');
const call = async (what: string, address: string, abi: any, functionName: string, args: unknown[], value?: bigint) => {
  const {request} = await c.simulateContract({account, address, abi, functionName, args, value});
  const gas = ((await c.estimateContractGas(request)) * 3n) / 2n;
  return done(await w.writeContract({...request, gas}), what);
};
const read = (address: string, abi: any, functionName: string, args: unknown[] = []) => c.readContract({address, abi, functionName, args}) as Promise<any>;
const erc = parseAbi(['function mint(address,uint256)', 'function balanceOf(address) view returns (uint256)', 'function deposit() payable', 'function transfer(address,uint256) returns (bool)']);

const CREATE2 = '0x4e59b44847b379578588920cA78FbF26c0B4956C';
const data = encodeDeployData({abi: market.abi, bytecode: market.bytecode.object, args: [account.address]});
const M = getCreate2Address({from: CREATE2, salt: zeroHash, bytecode: data});
if (!(await c.getCode({address: M}))) {
  const tx = {to: CREATE2, data: concat([zeroHash, data])};
  await done(await w.sendTransaction({...tx, gas: await gasFor(tx)}), 'TestMarket');
}
book.TestMarket = M;
save();
if (/^0x0+$/.test(await read(M, market.abi, 'manager'))) await call('start', M, market.abi, 'start', [MANAGER, DOLLAR]);
if ((await read(DOLLAR, erc, 'balanceOf', [M])) < 10n ** 15n) await call('dollars', DOLLAR, erc, 'mint', [M, 10n ** 16n]); // 10 billion

// Prices as the app shows them: each token from a network that has it.
const tokens = JSON.parse(readFileSync(new URL('../tokens.json', import.meta.url), 'utf8')) as {symbol: string; name: string; decimals: number}[];
const prices: Record<string, number> = JSON.parse(process.env.PRICES ?? '{}');
for (let round = 0; round < 3; round++)
  for (const n of ['mainnet', 'base', 'bsc', 'robinhood']) {
    const want = tokens.filter(t => !prices[t.symbol]).map(t => t.symbol);
    if (!want.length) break;
    const r = await fetch(`https://bitty.io/api/prices?network=${n}&symbols=${want.join(',')}`);
    if (r.ok) for (const [k, v] of Object.entries((await r.json()).prices)) if (Number(v) > 0) prices[k] = Number(v);
  }
const missing = tokens.filter(t => !prices[t.symbol]);
if (missing.length) throw new Error(`no price for ${missing.map(t => t.symbol)} (give PRICES='{"GLD":400}')`);

book.tokens ??= {};
const todo = [];
for (const t of tokens) {
  const at = await read(M, market.abi, 'tokenFor', ['t' + t.symbol]);
  book.tokens[t.symbol] = at;
  if ((await read(M, market.abi, 'listings', [at]))[0] === 0n) todo.push(t);
}
save();
const EACH = Number(process.env.EACH ?? 4);
for (let i = 0; i < todo.length; i += EACH) {
  const some = todo.slice(i, i + EACH);
  const args = some.map(t => ({name: `Test ${t.name} (Bitty)`, symbol: 't' + t.symbol, decimals: t.decimals, price: BigInt(Math.round(prices[t.symbol] * 1e8))}));
  await call(some.map(t => t.symbol).join(' '), M, market.abi, 'create', [args, 10_000_000n * 10n ** 6n]);
}

if (base) {
  // What Sepolia's own pools (web lib/testnet-pools) do there: USDT and ETH against USDC.
  const fund = async (what: string, token: string, decimals: number, price: number, spread: number, liquidityFor: (s: number, lo: number, hi: number) => number) => {
    if ((await read(M, market.abi, 'listings', [token]))[0] !== 0n) return;
    await call(`${what} pool`, M, market.abi, 'list', [token, decimals, BigInt(Math.round(price * 1e8))]);
    const s = Number(await read(M, market.abi, 'sqrtNow', [token])) / 2 ** 96;
    const tick = (x: number) => Math.floor((2 * Math.log(x)) / Math.log(1.0001));
    const lo = tick(s * Math.sqrt(1 - spread)), hi = tick(s * Math.sqrt(1 + spread)) + 1;
    const l = liquidityFor(s, 1.0001 ** (lo / 2), 1.0001 ** (hi / 2));
    await call(`${what} money`, M, market.abi, 'fund', [token, lo, hi, BigInt(Math.floor(l))]);
  };
  if ((await read(TUSDT, erc, 'balanceOf', [M])) < 10n ** 13n) await call('USDT', TUSDT, erc, 'mint', [M, 10n ** 14n]);
  await fund('USDT', TUSDT, 6, 1, 0.01, (s, lo) => 5e12 / (s - lo));
  const eth = parseEther(process.env.POOL_ETH ?? '0');
  if (eth > 0n && (await read(M, market.abi, 'listings', [WETH]))[0] === 0n) {
    await call('wrap ETH', WETH, erc, 'deposit', [], eth);
    await call('ETH for the market', WETH, erc, 'transfer', [M, eth]);
    const [, answer] = await read(ETH_FEED, parseAbi(['function latestRoundData() view returns (uint80,int256,uint256,uint256,uint80)']), 'latestRoundData');
    // Four fifths in the pool; the rest moves its price when ETH falls.
    await fund('ETH', WETH, 18, Number(answer) / 1e8, 0.3, (s, lo, hi) => (Number(eth) * 0.8) / (1 / s - 1 / hi));
  }
  if (!book.UniswapAdapter) {
    const a = art('../bridge/out/UniswapUniversalTradeProtocol.sol/UniswapUniversalTradeProtocol.json');
    // Universal Router 2.1.2, as on every other chain: the routes the server writes are in its format.
    const args = ['0x8702463e73f74d0b6765aBceb314Ef07aCb92650', '0x000000000022D473030F116dDEE9F6B43aC78BA3', '0x000000000F5fcD35885BfE4c700042cE7cb39554'];
    book.UniswapAdapter = (await done(await w.deployContract({abi: a.abi, bytecode: a.bytecode.object, args}), 'UniswapAdapter')).contractAddress;
    save();
  }
}
console.log(book.TestMarket, Object.keys(book.tokens).length, 'tokens', book.UniswapAdapter ?? '');
