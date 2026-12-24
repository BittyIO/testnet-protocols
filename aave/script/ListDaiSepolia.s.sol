// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.0;

import {Script, console} from 'forge-std/Script.sol';
import {IERC20} from 'openzeppelin-contracts/contracts/token/ERC20/IERC20.sol';
import {MockAggregator} from 'aave-v3-origin/contracts/mocks/oracle/CLAggregators/MockAggregator.sol';
import {IAaveV3ConfigEngine} from 'aave-v3-origin/contracts/extensions/v3-config-engine/IAaveV3ConfigEngine.sol';
import {IACLManager} from 'aave-v3-origin/contracts/interfaces/IACLManager.sol';
import {IPool} from 'aave-v3-origin/contracts/interfaces/IPool.sol';
import {AaveProtocolDataProvider} from 'aave-v3-origin/contracts/helpers/AaveProtocolDataProvider.sol';
import {BittySepoliaDaiListing, SEPOLIA_DAI} from '../src/BittySepoliaDaiListing.sol';

interface IAaveFaucet {
  function mint(address token, address to, uint256 amount) external returns (uint256);
}

/**
 * @notice Lists DAI on the Bitty Sepolia Aave market and gives it a nonzero supply rate: the sender
 *         supplies DAI and borrows most of it back against itself (70% utilisation).
 *
 *   forge script script/ListDaiSepolia.s.sol --rpc-url sepolia --private-key $PK --broadcast --slow
 *
 * From the market's pool admin (the key DeployAaveSepolia ran from). DAI is minted from Aave's
 * public faucet; only gas is needed. Prints the DAI addresses to add to deployments/sepolia.json.
 */
contract ListDaiSepolia is Script {
  address constant AAVE_FAUCET = 0xC959483DBa39aa9E78757139af0e9a2EDEb3f42D;
  int256 constant STABLE_PRICE = 1e8;
  uint256 constant DAI_SUPPLY = 10 ether;
  uint256 constant DAI_BORROW = 7 ether;

  function run() external {
    address me = msg.sender;
    string memory json = vm.readFile(vm.envOr('AAVE_DEPLOYMENTS', string('deployments/sepolia.json')));
    IACLManager acl = IACLManager(vm.parseJsonAddress(json, '.ACLManager'));
    IAaveV3ConfigEngine engine = IAaveV3ConfigEngine(vm.parseJsonAddress(json, '.ConfigEngine'));
    IPool pool = IPool(vm.parseJsonAddress(json, '.Pool'));
    AaveProtocolDataProvider dp = AaveProtocolDataProvider(
      vm.parseJsonAddress(json, '.AaveProtocolDataProvider')
    );
    require(acl.isPoolAdmin(me), 'run from the market pool admin (the DeployAaveSepolia key)');
    (address existing, , ) = dp.getReserveTokensAddresses(SEPOLIA_DAI);
    require(existing == address(0), 'DAI is already listed');

    vm.startBroadcast();
    address daiFeed = address(new MockAggregator(STABLE_PRICE));
    BittySepoliaDaiListing listing = new BittySepoliaDaiListing(engine, acl, daiFeed);
    acl.addPoolAdmin(address(listing));
    listing.execute();

    uint256 have = IERC20(SEPOLIA_DAI).balanceOf(me);
    if (have < DAI_SUPPLY) IAaveFaucet(AAVE_FAUCET).mint(SEPOLIA_DAI, me, DAI_SUPPLY - have);
    IERC20(SEPOLIA_DAI).approve(address(pool), DAI_SUPPLY);
    pool.supply(SEPOLIA_DAI, DAI_SUPPLY, me, 0);
    pool.borrow(SEPOLIA_DAI, DAI_BORROW, 2, 0, me);
    vm.stopBroadcast();

    require(!acl.isPoolAdmin(address(listing)), 'listing kept pool admin');
    (address aToken, , address vToken) = dp.getReserveTokensAddresses(SEPOLIA_DAI);
    require(aToken != address(0), 'DAI not listed');
    (, , , , , uint256 liquidityRate, , , , , , ) = dp.getReserveData(SEPOLIA_DAI);
    console.log('add to deployments/sepolia.json:');
    console.log('  DAI', SEPOLIA_DAI);
    console.log('  PriceFeed_DAI', daiFeed);
    console.log('  aToken_DAI', aToken);
    console.log('  variableDebtToken_DAI', vToken);
    console.log('DAI liquidityRate (ray)', liquidityRate);
  }
}
