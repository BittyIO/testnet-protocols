// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.0;

import {AaveV3Payload} from 'aave-v3-origin/contracts/extensions/v3-config-engine/AaveV3Payload.sol';
import {IAaveV3ConfigEngine as IEngine} from 'aave-v3-origin/contracts/extensions/v3-config-engine/IAaveV3ConfigEngine.sol';
import {EngineFlags} from 'aave-v3-origin/contracts/extensions/v3-config-engine/EngineFlags.sol';
import {IACLManager} from 'aave-v3-origin/contracts/interfaces/IACLManager.sol';
import {IAccessControl} from 'openzeppelin-contracts/contracts/access/IAccessControl.sol';

address constant SEPOLIA_USDT = 0xaA8E23Fb1079EA71e0a56F48a2aA51851D8433D0;
address constant SEPOLIA_USDC = 0x1c7D4B196Cb0C7B01d743Fbc6116a902379C7238;
address constant SEPOLIA_WETH = 0x7b79995e5f793A07Bc00c21412e50Ecae098E7f9;

/**
 * @notice Lists the Bitty guard's Sepolia assets on the market through Aave's config engine, the
 *         same path Aave governance uses. It is granted pool admin for the one `execute` and gives
 *         the role up at the end, so the deployer stays the market's only admin.
 */
contract BittySepoliaListing is AaveV3Payload {
  address public constant USDT = SEPOLIA_USDT;
  address public constant USDC = SEPOLIA_USDC;
  address public constant WETH = SEPOLIA_WETH;

  address public immutable USDT_FEED;
  address public immutable USDC_FEED;
  address public immutable WETH_FEED;
  IACLManager public immutable ACL_MANAGER;

  constructor(
    IEngine engine,
    IACLManager aclManager,
    address usdtFeed,
    address usdcFeed,
    address wethFeed
  ) AaveV3Payload(engine) {
    ACL_MANAGER = aclManager;
    USDT_FEED = usdtFeed;
    USDC_FEED = usdcFeed;
    WETH_FEED = wethFeed;
  }

  function newListings() public view virtual override returns (IEngine.Listing[] memory listings) {
    // Mainnet-like stablecoin curve: a small borrow already gives a visible supply rate.
    IEngine.InterestRateInputData memory stableRates = IEngine.InterestRateInputData({
      optimalUsageRatio: 90_00,
      baseVariableBorrowRate: 0,
      variableRateSlope1: 6_00,
      variableRateSlope2: 60_00
    });
    IEngine.InterestRateInputData memory wethRates = IEngine.InterestRateInputData({
      optimalUsageRatio: 90_00,
      baseVariableBorrowRate: 0,
      variableRateSlope1: 3_00,
      variableRateSlope2: 80_00
    });

    listings = new IEngine.Listing[](3);
    listings[0] = _stable(USDT, 'USDT', USDT_FEED, stableRates);
    listings[1] = _stable(USDC, 'USDC', USDC_FEED, stableRates);
    listings[2] = IEngine.Listing({
      asset: WETH,
      assetSymbol: 'WETH',
      priceFeed: WETH_FEED,
      rateStrategyParams: wethRates,
      enabledToBorrow: EngineFlags.ENABLED,
      flashloanable: EngineFlags.ENABLED,
      ltv: 80_00,
      liqThreshold: 83_00,
      liqBonus: 5_00,
      reserveFactor: 15_00,
      supplyCap: 0,
      borrowCap: 0,
      liqProtocolFee: 10_00
    });
  }

  function _stable(
    address asset,
    string memory symbol,
    address feed,
    IEngine.InterestRateInputData memory rates
  ) private pure returns (IEngine.Listing memory) {
    return
      IEngine.Listing({
        asset: asset,
        assetSymbol: symbol,
        priceFeed: feed,
        rateStrategyParams: rates,
        enabledToBorrow: EngineFlags.ENABLED,
        flashloanable: EngineFlags.ENABLED,
        ltv: 75_00,
        liqThreshold: 78_00,
        liqBonus: 5_00,
        reserveFactor: 10_00,
        supplyCap: 0,
        borrowCap: 0,
        liqProtocolFee: 10_00
      });
  }

  function getPoolContext() public pure virtual override returns (IEngine.PoolContext memory) {
    return IEngine.PoolContext({networkName: 'Bitty Sepolia', networkAbbreviation: 'BitSep'});
  }

  function _postExecute() internal override {
    IAccessControl(address(ACL_MANAGER)).renounceRole(ACL_MANAGER.POOL_ADMIN_ROLE(), address(this));
  }
}
