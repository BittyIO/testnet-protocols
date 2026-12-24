// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.0;

import {Script, console} from 'forge-std/Script.sol';
import {IERC20} from 'openzeppelin-contracts/contracts/token/ERC20/IERC20.sol';
import {IPool} from 'aave-v3-origin/contracts/interfaces/IPool.sol';
import {AaveProtocolDataProvider} from 'aave-v3-origin/contracts/helpers/AaveProtocolDataProvider.sol';
import {SEPOLIA_USDT, SEPOLIA_USDC, SEPOLIA_WETH} from '../src/BittySepoliaListing.sol';

interface IWETH {
  function deposit() external payable;
}

// Aave's public Sepolia faucet, the owner and only minter of the guard's USDT.
interface IAaveFaucet {
  function mint(address token, address to, uint256 amount) external returns (uint256);
}

/**
 * @notice Gives the new market a nonzero supply rate: the sender supplies WETH as collateral plus a
 *         little USDT and USDC, then borrows most of the stablecoins back (80% utilisation) and a
 *         little WETH, so all three reserves carry a liquidityRate.
 *
 *   forge script script/SeedAaveSepolia.s.sol --rpc-url sepolia --private-key $PK --broadcast --slow
 *
 * Needs 0.01 WETH (wraps ETH for any shortfall), 5 USDT (minted from Aave's public faucet for any
 * shortfall) and 5 USDC (Circle's faucet, https://faucet.circle.com; no on-chain mint), plus gas.
 * The position stays open; repaying it returns the rates to zero.
 */
contract SeedAaveSepolia is Script {
  address constant AAVE_FAUCET = 0xC959483DBa39aa9E78757139af0e9a2EDEb3f42D;

  uint256 constant WETH_SUPPLY = 0.01 ether;
  uint256 constant WETH_BORROW = 0.004 ether;
  uint256 constant STABLE_SUPPLY = 5e6;
  uint256 constant STABLE_BORROW = 4e6;

  function run() external {
    address me = msg.sender;
    string memory json = vm.readFile(vm.envOr('AAVE_DEPLOYMENTS', string('deployments/sepolia.json')));
    IPool pool = IPool(vm.parseJsonAddress(json, '.Pool'));
    AaveProtocolDataProvider dp = AaveProtocolDataProvider(
      vm.parseJsonAddress(json, '.AaveProtocolDataProvider')
    );

    require(
      IERC20(SEPOLIA_USDC).balanceOf(me) >= STABLE_SUPPLY,
      'need 5 USDC: https://faucet.circle.com'
    );

    vm.startBroadcast();
    uint256 weth = IERC20(SEPOLIA_WETH).balanceOf(me);
    if (weth < WETH_SUPPLY) IWETH(SEPOLIA_WETH).deposit{value: WETH_SUPPLY - weth}();
    uint256 usdt = IERC20(SEPOLIA_USDT).balanceOf(me);
    if (usdt < STABLE_SUPPLY) IAaveFaucet(AAVE_FAUCET).mint(SEPOLIA_USDT, me, STABLE_SUPPLY - usdt);

    _supply(pool, SEPOLIA_WETH, WETH_SUPPLY, me);
    _supply(pool, SEPOLIA_USDT, STABLE_SUPPLY, me);
    _supply(pool, SEPOLIA_USDC, STABLE_SUPPLY, me);

    pool.borrow(SEPOLIA_USDT, STABLE_BORROW, 2, 0, me);
    pool.borrow(SEPOLIA_USDC, STABLE_BORROW, 2, 0, me);
    pool.borrow(SEPOLIA_WETH, WETH_BORROW, 2, 0, me);
    vm.stopBroadcast();

    _log(dp, 'USDT', SEPOLIA_USDT);
    _log(dp, 'USDC', SEPOLIA_USDC);
    _log(dp, 'WETH', SEPOLIA_WETH);
    (, , , , , uint256 healthFactor) = pool.getUserAccountData(me);
    console.log('health factor (1e18)', healthFactor);
  }

  function _supply(IPool pool, address asset, uint256 amount, address me) internal {
    IERC20(asset).approve(address(pool), amount);
    pool.supply(asset, amount, me, 0);
  }

  function _log(AaveProtocolDataProvider dp, string memory symbol, address asset) internal view {
    (, , , , , uint256 liquidityRate, uint256 borrowRate, , , , , ) = dp.getReserveData(asset);
    console.log(symbol);
    console.log('  liquidityRate (ray)', liquidityRate);
    console.log('  variableBorrowRate (ray)', borrowRate);
  }
}
