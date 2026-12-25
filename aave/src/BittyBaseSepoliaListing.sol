// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.0;

import {IAaveV3ConfigEngine as IEngine} from 'aave-v3-origin/contracts/extensions/v3-config-engine/IAaveV3ConfigEngine.sol';
import {IACLManager} from 'aave-v3-origin/contracts/interfaces/IACLManager.sol';
import {BittySepoliaListing} from './BittySepoliaListing.sol';

address constant TUSDT = 0x7ddbc19aBF92078322eBEc304F470fe150436558;
address constant TUSDC = 0xEDa57f3871A2B416dcd2fCF1aE165B5216B715f7;
address constant BASE_WETH = 0x4200000000000000000000000000000000000006;

/// @notice Sepolia's listing on the same terms, for Base Sepolia: Bitty's own test dollars and WETH.
contract BittyBaseSepoliaListing is BittySepoliaListing {
  constructor(
    IEngine engine,
    IACLManager aclManager,
    address usdtFeed,
    address usdcFeed,
    address wethFeed
  ) BittySepoliaListing(engine, aclManager, usdtFeed, usdcFeed, wethFeed) {}

  function newListings() public view override returns (IEngine.Listing[] memory listings) {
    listings = super.newListings();
    listings[0].asset = TUSDT;
    listings[1].asset = TUSDC;
    listings[2].asset = BASE_WETH;
  }

  function getPoolContext() public pure override returns (IEngine.PoolContext memory) {
    return
      IEngine.PoolContext({networkName: 'Bitty Base Sepolia', networkAbbreviation: 'BitBasSep'});
  }
}
