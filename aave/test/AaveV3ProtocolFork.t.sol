// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.0;

import {Test, console} from 'forge-std/Test.sol';
import {IERC20} from 'openzeppelin-contracts/contracts/token/ERC20/IERC20.sol';
import {ERC1967Proxy} from 'openzeppelin-contracts/contracts/proxy/ERC1967/ERC1967Proxy.sol';
import {AaveProtocolDataProvider} from 'aave-v3-origin/contracts/helpers/AaveProtocolDataProvider.sol';
import {SEPOLIA_USDT, SEPOLIA_USDC, SEPOLIA_WETH} from '../src/BittySepoliaListing.sol';

interface IAaveV3Adapter {
  function initialize(address owner) external;
  function aaveV3() external view returns (address);
  function poolDataProvider() external view returns (address);
  function deposit(address asset, uint256 amount) external;
  function withdraw(address asset, uint256 amount, address recipient) external returns (uint256);
  function getBalance(address asset) external view returns (uint256);
  function feeOwed(address asset) external view returns (uint256);
}

/**
 * @notice Runs protocol-store's real AaveV3Protocol, as compiled there, against the market this
 *         project deployed and seeded on a local Sepolia fork. This contract plays the vault: it owns
 *         the adapter proxy and holds the aTokens.
 *
 *   AAVE_DEPLOYMENTS=deployments/fork.json forge test --fork-url http://127.0.0.1:8561 -vv
 */
contract AaveV3ProtocolForkTest is Test {
  string constant ADAPTER_ARTIFACT = '../lib/protocol-store/out/AaveV3Protocol.sol/AaveV3Protocol.json';

  address provider;
  AaveProtocolDataProvider dp;
  IAaveV3Adapter adapter;

  function setUp() public {
    string memory json = vm.readFile(vm.envOr('AAVE_DEPLOYMENTS', string('deployments/fork.json')));
    provider = vm.parseJsonAddress(json, '.PoolAddressesProvider');
    dp = AaveProtocolDataProvider(vm.parseJsonAddress(json, '.AaveProtocolDataProvider'));

    address impl = deployCode(ADAPTER_ARTIFACT, abi.encode(provider, address(dp)));
    adapter = IAaveV3Adapter(
      address(new ERC1967Proxy(impl, abi.encodeCall(IAaveV3Adapter.initialize, (address(this)))))
    );
  }

  function test_usdt() public {
    _roundTrip(SEPOLIA_USDT, 1_000e6);
  }

  function test_usdc() public {
    _roundTrip(SEPOLIA_USDC, 1_000e6);
  }

  function test_weth() public {
    _roundTrip(SEPOLIA_WETH, 1 ether);
  }

  function _roundTrip(address asset, uint256 amount) internal {
    (, , , , , uint256 rate, , , , , , ) = dp.getReserveData(asset);
    assertGt(rate, 0, 'market not seeded');
    console.log('liquidityRate before deposit (ray)', rate);

    (address aToken, , ) = dp.getReserveTokensAddresses(asset);
    deal(asset, address(this), amount);
    IERC20(asset).approve(address(adapter), amount);
    adapter.deposit(asset, amount);
    assertApproxEqAbs(IERC20(aToken).balanceOf(address(this)), amount, 1, 'aTokens to the vault');

    vm.warp(block.timestamp + 30 days);
    uint256 grown = IERC20(aToken).balanceOf(address(this));
    assertGt(grown, amount, 'no interest accrued');
    console.log('aToken after 30 days', grown);
    console.log('fee owed', adapter.feeOwed(asset));

    IERC20(aToken).approve(address(adapter), type(uint256).max);
    address recipient = makeAddr('recipient');
    uint256 delivered = adapter.withdraw(asset, type(uint256).max, recipient);
    console.log('delivered on full withdraw', delivered);
    assertEq(IERC20(asset).balanceOf(recipient), delivered);
    assertGt(delivered, amount, 'gain net of fee');
    assertEq(adapter.getBalance(asset), 0);
  }
}
