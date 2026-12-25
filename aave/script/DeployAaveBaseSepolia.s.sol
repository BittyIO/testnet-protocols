// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.0;

import {Script, console} from 'forge-std/Script.sol';
import {AaveV3BatchOrchestration} from 'aave-v3-origin/deployments/projects/aave-v3-batched/AaveV3BatchOrchestration.sol';
import {Roles, MarketConfig, DeployFlags, MarketReport} from 'aave-v3-origin/deployments/interfaces/IMarketReportTypes.sol';
import {MockAggregator} from 'aave-v3-origin/contracts/mocks/oracle/CLAggregators/MockAggregator.sol';
import {IAaveV3ConfigEngine} from 'aave-v3-origin/contracts/extensions/v3-config-engine/IAaveV3ConfigEngine.sol';
import {IACLManager} from 'aave-v3-origin/contracts/interfaces/IACLManager.sol';
import {AaveProtocolDataProvider} from 'aave-v3-origin/contracts/helpers/AaveProtocolDataProvider.sol';
import {BittyBaseSepoliaListing, TUSDT, TUSDC, BASE_WETH} from '../src/BittyBaseSepoliaListing.sol';

/**
 * @notice Deploys an unmodified Aave v3 market (aave-v3-origin's batched deployment) and lists Bitty's
 *         own test USDT and USDC and WETH on it, all in one broadcast from the sender, who stays market
 *         owner, pool admin and emergency admin.
 *
 *   forge script script/DeployAaveBaseSepolia.s.sol --rpc-url base-sepolia --private-key $PK --broadcast --slow
 *
 * Writes deployments/base-sepolia.json (AAVE_DEPLOYMENTS overrides the path, which the fork rehearsal uses).
 */
contract DeployAaveBaseSepolia is Script {
  // The test dollars have no Chainlink feeds; fixed prices are enough for a yield market.
  int256 constant STABLE_PRICE = 1e8;
  int256 constant WETH_PRICE = 3000e8;

  function run() external {
    address deployer = msg.sender;
    console.log('deployer', deployer);

    Roles memory roles = Roles({marketOwner: deployer, poolAdmin: deployer, emergencyAdmin: deployer});

    vm.startBroadcast();
    address usdtFeed = address(new MockAggregator(STABLE_PRICE));
    address usdcFeed = address(new MockAggregator(STABLE_PRICE));
    address wethFeed = address(new MockAggregator(WETH_PRICE));

    MarketConfig memory config;
    config.marketId = 'Bitty Base Sepolia Aave V3 Market';
    config.providerId = 8081;
    config.oracleDecimals = 8;
    config.flashLoanPremium = 0.0005e4;
    config.wrappedNativeToken = BASE_WETH;
    config.networkBaseTokenPriceInUsdProxyAggregator = wethFeed;
    config.marketReferenceCurrencyPriceInUsdProxyAggregator = usdcFeed;

    DeployFlags memory flags;
    MarketReport memory empty;
    MarketReport memory r = AaveV3BatchOrchestration.deployAaveV3(deployer, roles, config, flags, empty);

    BittyBaseSepoliaListing listing = new BittyBaseSepoliaListing(
      IAaveV3ConfigEngine(r.configEngine),
      IACLManager(r.aclManager),
      usdtFeed,
      usdcFeed,
      wethFeed
    );
    IACLManager(r.aclManager).addPoolAdmin(address(listing));
    listing.execute();
    vm.stopBroadcast();

    require(!IACLManager(r.aclManager).isPoolAdmin(address(listing)), 'listing kept pool admin');
    _write(r, usdtFeed, usdcFeed, wethFeed);
  }

  function _write(MarketReport memory r, address usdtFeed, address usdcFeed, address wethFeed) internal {
    string memory k = 'aave';
    vm.serializeAddress(k, 'PoolAddressesProvider', r.poolAddressesProvider);
    vm.serializeAddress(k, 'PoolAddressesProviderRegistry', r.poolAddressesProviderRegistry);
    vm.serializeAddress(k, 'Pool', r.poolProxy);
    vm.serializeAddress(k, 'PoolConfigurator', r.poolConfiguratorProxy);
    vm.serializeAddress(k, 'AaveProtocolDataProvider', r.protocolDataProvider);
    vm.serializeAddress(k, 'UiPoolDataProviderV3', r.uiPoolDataProvider);
    vm.serializeAddress(k, 'AaveOracle', r.aaveOracle);
    vm.serializeAddress(k, 'ACLManager', r.aclManager);
    vm.serializeAddress(k, 'DefaultInterestRateStrategy', r.defaultInterestRateStrategy);
    vm.serializeAddress(k, 'ConfigEngine', r.configEngine);
    vm.serializeAddress(k, 'Treasury', r.treasury);
    vm.serializeAddress(k, 'WrappedTokenGatewayV3', r.wrappedTokenGateway);
    vm.serializeAddress(k, 'RewardsController', r.rewardsControllerProxy);
    vm.serializeAddress(k, 'PriceFeed_USDT', usdtFeed);
    vm.serializeAddress(k, 'PriceFeed_USDC', usdcFeed);
    vm.serializeAddress(k, 'PriceFeed_WETH', wethFeed);

    AaveProtocolDataProvider dp = AaveProtocolDataProvider(r.protocolDataProvider);
    _reserve(dp, k, 'USDT', TUSDT);
    _reserve(dp, k, 'USDC', TUSDC);
    string memory json = _reserve(dp, k, 'WETH', BASE_WETH);

    string memory path = vm.envOr('AAVE_DEPLOYMENTS', string('deployments/base-sepolia.json'));
    vm.writeJson(json, path);
    console.log('PoolAddressesProvider', r.poolAddressesProvider);
    console.log('Pool', r.poolProxy);
    console.log('AaveProtocolDataProvider', r.protocolDataProvider);
    console.log('AaveOracle', r.aaveOracle);
    console.log('written', path);
  }

  function _reserve(
    AaveProtocolDataProvider dp,
    string memory k,
    string memory symbol,
    address asset
  ) internal returns (string memory json) {
    (address aToken, , address vToken) = dp.getReserveTokensAddresses(asset);
    require(aToken != address(0), string.concat(symbol, ' not listed'));
    vm.serializeAddress(k, symbol, asset);
    vm.serializeAddress(k, string.concat('aToken_', symbol), aToken);
    json = vm.serializeAddress(k, string.concat('variableDebtToken_', symbol), vToken);
  }
}
