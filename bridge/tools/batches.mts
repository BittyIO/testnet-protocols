// Writes the guard's calls to deployments/<net>.batch, for guard/script/governance/timelock.sh.
import {readFileSync, writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
const req = createRequire(import.meta.url);
const {encodeAbiParameters, encodeFunctionData, keccak256, parseAbi, toBytes} = req('viem');
const TUSDC = '0xEDa57f3871A2B416dcd2fCF1aE165B5216B715f7', TUSDT = '0x7ddbc19aBF92078322eBEc304F470fe150436558';
const NETS = {
  sepolia: {to: 84532n, weth: '0x7b79995e5f793A07Bc00c21412e50Ecae098E7f9', usdc: '0x1c7D4B196Cb0C7B01d743Fbc6116a902379C7238',
    old: ['0x4156E9c69908dBbC12D13b0dD933ADFe97cB11D4', '0x3B42ff172b5d9dcf240fbd590276F5a97fC5CC25']},
  'base-sepolia': {to: 11155111n, weth: '0x4200000000000000000000000000000000000006', usdc: '0x036CbD53842c5426634e7929541eC2318f3dCF7e',
    old: ['0x3d1f3E6aB0F77b6Ce47bAd388E096aBc27Fdb2a9']},
} as const;
const dir = process.env.BOOK_DIR ?? new URL('../deployments', import.meta.url).pathname;
const abi = parseAbi(['function addAssets(address[],uint8[])', 'function addProtocols(address[],uint8[])', 'function deprecateProtocols(address[])', 'function setUint(bytes32,uint256)']);
const key = (token: string, to: bigint) => keccak256(encodeAbiParameters([{type: 'bytes32'}, {type: 'address'}, {type: 'uint256'}], [keccak256(toBytes('bitty.bridge.across.route')), token, to]));
const route = (out: string, dec: number) => BigInt(out) | (BigInt(dec) << 160n) | (100n << 168n); // the bridge may keep 1%
for (const [net, n] of Object.entries(NETS)) {
  const book = JSON.parse(readFileSync(`${dir}/${net}.json`, 'utf8'));
  const other = net === 'sepolia' ? NETS['base-sepolia'].weth : NETS.sepolia.weth;
  const add = net === 'sepolia' ? [[book.SkyAdapter, book.AcrossAdapter], [1, 5]] : [[book.AcrossAdapter], [5]];
  const calls: [string, string, unknown[]][] = [
    ['tUSDC, tUSDT: stablecoin, market-tradable, bridgeable', 'addAssets', [[TUSDC, TUSDT], [13, 13]]],
    ['the adapters for our coins', 'addProtocols', add],
    ['the ones they replace', 'deprecateProtocols', [n.old]],
    ['route tUSDC', 'setUint', [key(TUSDC, n.to), route(TUSDC, 6)]],
    ['route tUSDT', 'setUint', [key(TUSDT, n.to), route(TUSDT, 6)]],
    ['route ETH', 'setUint', [key(n.weth, n.to), route(other, 18)]],
    ["no route for Circle's USDC", 'setUint', [key(n.usdc, n.to), 0n]],
  ];
  writeFileSync(`${dir}/${net}.batch`, calls.map(([what, functionName, args]) => `# ${what}\nguard ${encodeFunctionData({abi, functionName, args})}\n`).join(''));
}
