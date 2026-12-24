// Writes the guard's calls to deployments/<net>-<n>.batch, for bridge/owner-guard.sh: every token of the
// market as crypto that trades on Uniswap, priced by itself, and Base Sepolia's Uniswap adapter.
import {readFileSync, writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
const {encodeFunctionData, parseAbi, zeroAddress} = createRequire(new URL('../../bridge/package.json', import.meta.url))('viem');
const dir = process.env.BOOK_DIR ?? new URL('../deployments', import.meta.url).pathname;
const abi = parseAbi(['function addAssets(address[],uint8[])', 'function setPriceFeeds(address[],address[],uint32[],address[])', 'function addProtocols(address[],uint8[])']);
const EACH = 11; // as many as fit in one transaction on Sepolia, where storing costs the most
const MONTH = 30 * 24 * 3600;
for (const net of ['sepolia', 'base-sepolia']) {
  const book = JSON.parse(readFileSync(`${dir}/${net}.json`, 'utf8'));
  const all = Object.entries(book.tokens) as [string, string][];
  for (let i = 0, n = 1; i < all.length; i += EACH, n++) {
    const some = all.slice(i, i + EACH), at = some.map(([, a]) => a);
    const calls: [string, string, unknown[]][] = [
      [some.map(([s]) => s).join(' '), 'addAssets', [at, at.map(() => 6)]],
      ['each its own price feed', 'setPriceFeeds', [at, at, at.map(() => MONTH), at.map(() => zeroAddress)]],
    ];
    if (net === 'base-sepolia' && n === 1) calls.push(['Uniswap', 'addProtocols', [[book.UniswapAdapter], [3]]]);
    writeFileSync(`${dir}/${net}-${n}.batch`, calls.map(([what, functionName, args]) => `# ${what}\nguard ${encodeFunctionData({abi, functionName, args})}\n`).join(''));
  }
}
