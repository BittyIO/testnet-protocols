// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.0;

import {AaveV3Payload} from 'aave-v3-origin/contracts/extensions/v3-config-engine/AaveV3Payload.sol';
import {IAaveV3ConfigEngine as IEngine} from 'aave-v3-origin/contracts/extensions/v3-config-engine/IAaveV3ConfigEngine.sol';
import {EngineFlags} from 'aave-v3-origin/contracts/extensions/v3-config-engine/EngineFlags.sol';
import {IACLManager} from 'aave-v3-origin/contracts/interfaces/IACLManager.sol';
import {IAccessControl} from 'openzeppelin-contracts/contracts/access/IAccessControl.sol';

/**
 * @notice Lists Bitty's own test dollars (../test-coins) on Bitty's Sepolia Aave market, on the terms
 *         USDC, USDT and DAI have. Granted pool admin for the one `execute`, and gives the role up at
 *         the end.
 */
contract BittySepoliaTestCoinListing is AaveV3Payload {
  address public constant TUSDC = 0xEDa57f3871A2B416dcd2fCF1aE165B5216B715f7;
  address public constant TUSDT = 0x7ddbc19aBF92078322eBEc304F470fe150436558;

  address public immutable USDC_FEED;
  address public immutable USDT_FEED;
  IACLManager public immutable ACL_MANAGER;

  constructor(
    IEngine engine,
    IACLManager aclManager,
    address usdcFeed,
    address usdtFeed
  ) AaveV3Payload(engine) {
    ACL_MANAGER = aclManager;
    USDC_FEED = usdcFeed;
    USDT_FEED = usdtFeed;
  }

  function newListings() public view override returns (IEngine.Listing[] memory listings) {
    listings = new IEngine.Listing[](2);
    listings[0] = _stable(TUSDC, 'tUSDC', USDC_FEED);
    listings[1] = _stable(TUSDT, 'tUSDT', USDT_FEED);
  }

  function _stable(
    address asset,
    string memory symbol,
    address feed
  ) private pure returns (IEngine.Listing memory) {
    return
      IEngine.Listing({
        asset: asset,
        assetSymbol: symbol,
        priceFeed: feed,
        rateStrategyParams: IEngine.InterestRateInputData({
          optimalUsageRatio: 90_00,
          baseVariableBorrowRate: 0,
          variableRateSlope1: 6_00,
          variableRateSlope2: 60_00
        }),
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

  function getPoolContext() public pure override returns (IEngine.PoolContext memory) {
    return IEngine.PoolContext({networkName: 'Bitty Sepolia', networkAbbreviation: 'BitSep'});
  }

  function _postExecute() internal override {
    IAccessControl(address(ACL_MANAGER)).renounceRole(ACL_MANAGER.POOL_ADMIN_ROLE(), address(this));
  }
}
