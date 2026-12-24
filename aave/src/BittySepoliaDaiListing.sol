// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.0;

import {AaveV3Payload} from 'aave-v3-origin/contracts/extensions/v3-config-engine/AaveV3Payload.sol';
import {IAaveV3ConfigEngine as IEngine} from 'aave-v3-origin/contracts/extensions/v3-config-engine/IAaveV3ConfigEngine.sol';
import {EngineFlags} from 'aave-v3-origin/contracts/extensions/v3-config-engine/EngineFlags.sol';
import {IACLManager} from 'aave-v3-origin/contracts/interfaces/IACLManager.sol';
import {IAccessControl} from 'openzeppelin-contracts/contracts/access/IAccessControl.sol';

// Aave's public Sepolia faucet DAI: the one with a Uniswap DAI/USDC pool on Sepolia, and mintable by
// anyone from the faucet (0xC959…f42D), so a tester can get some.
address constant SEPOLIA_DAI = 0xFF34B3d4Aee8ddCd6F9AFFFB6Fe49bD371b8a357;

/**
 * @notice Lists DAI on Bitty's Sepolia Aave market (the anti-freeze stablecoin's yield), through the
 *         config engine as BittySepoliaListing listed the first three. Same stablecoin terms as USDT
 *         and USDC. Granted pool admin for the one `execute`, and gives the role up at the end.
 */
contract BittySepoliaDaiListing is AaveV3Payload {
  address public constant DAI = SEPOLIA_DAI;

  address public immutable DAI_FEED;
  IACLManager public immutable ACL_MANAGER;

  constructor(IEngine engine, IACLManager aclManager, address daiFeed) AaveV3Payload(engine) {
    ACL_MANAGER = aclManager;
    DAI_FEED = daiFeed;
  }

  function newListings() public view override returns (IEngine.Listing[] memory listings) {
    listings = new IEngine.Listing[](1);
    listings[0] = IEngine.Listing({
      asset: DAI,
      assetSymbol: 'DAI',
      priceFeed: DAI_FEED,
      // The stablecoin curve the market's USDT and USDC have.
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
