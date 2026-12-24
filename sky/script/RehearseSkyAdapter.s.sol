// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.21;

import {Script, console2} from "forge-std/Script.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

interface IERC20 {
    function balanceOf(address) external view returns (uint256);
    function approve(address, uint256) external returns (bool);
}

interface IAdapter {
    function initialize(address) external;
    function deposit(address, uint256) external;
    function withdraw(address, uint256, address) external returns (uint256);
    function getBalance(address) external view returns (uint256);
    function feeOwed(address) external view returns (uint256);
    function principalOf(address) external view returns (uint256);
    function versionName() external view returns (string memory);
    function owner() external view returns (address);
}

interface ISUsds {
    function ssr() external view returns (uint256);
    function chi() external view returns (uint192);
    function convertToAssets(uint256) external view returns (uint256);
    function balanceOf(address) external view returns (uint256);
    function drip() external returns (uint256);
}

/**
 * Fork-only rehearsal: drives Bitty's real SkyV1Protocol (built in protocol-store, not copied) against the
 * stack from deployments/sky-fork-rehearsal.json, the broadcaster playing the vault that owns the clone.
 * One phase per run so the fork's clock can be moved between them:
 *   PHASE = deploy | deposit | partial | full | report
 */
contract RehearseSkyAdapter is Script {
    string constant BOOK = "deployments/sky-fork-rehearsal.json";
    string constant ADAPTER = "deployments/sky-fork-adapter.json";
    string constant ARTIFACT = "../lib/protocol-store/out/SkyV1Protocol.sol/SkyV1Protocol.json";

    uint256 constant DEPOSIT = 1_000e6;
    uint256 constant PARTIAL = 400e6;

    function run() external {
        string memory book = vm.readFile(BOOK);
        address usdc = vm.parseJsonAddress(book, ".USDC");
        address usds = vm.parseJsonAddress(book, ".USDS");
        address sUsds = vm.parseJsonAddress(book, ".sUSDS");
        address psm = vm.parseJsonAddress(book, ".LitePsm");
        bytes32 phase = keccak256(bytes(vm.envString("PHASE")));

        if (phase == keccak256("deploy")) {
            vm.startBroadcast();
            (, address vaultEoa,) = vm.readCallers();
            address impl = vm.deployCode(ARTIFACT, abi.encode(usdc, usds, sUsds, psm));
            address proxy = address(new ERC1967Proxy(impl, abi.encodeCall(IAdapter.initialize, (vaultEoa))));
            vm.stopBroadcast();
            vm.writeJson(vm.serializeAddress("a", "proxy", proxy), ADAPTER);
            vm.writeJson(vm.serializeAddress("a", "impl", impl), ADAPTER);
            console2.log("impl ", impl);
            console2.log("proxy", proxy);
            console2.log("version", IAdapter(proxy).versionName());
            return;
        }

        IAdapter adapter = IAdapter(vm.parseJsonAddress(vm.readFile(ADAPTER), ".proxy"));
        address vault = adapter.owner();

        if (phase == keccak256("deposit")) {
            vm.startBroadcast();
            IERC20(usdc).approve(address(adapter), DEPOSIT);
            IERC20(sUsds).approve(address(adapter), type(uint256).max);
            adapter.deposit(usdc, DEPOSIT);
            vm.stopBroadcast();
        } else if (phase == keccak256("partial")) {
            uint256 before = IERC20(usdc).balanceOf(vault);
            vm.startBroadcast();
            adapter.withdraw(usdc, PARTIAL, vault);
            vm.stopBroadcast();
            console2.log("partial: USDC received", IERC20(usdc).balanceOf(vault) - before);
        } else if (phase == keccak256("full")) {
            uint256 before = IERC20(usdc).balanceOf(vault);
            vm.startBroadcast();
            adapter.withdraw(usdc, type(uint256).max, vault);
            vm.stopBroadcast();
            console2.log("full: USDC received", IERC20(usdc).balanceOf(vault) - before);
        }
        _report(adapter, vault, usdc, usds, sUsds, psm);
    }

    function _report(IAdapter adapter, address vault, address usdc, address usds, address sUsds, address psm)
        internal
        view
    {
        ISUsds s = ISUsds(sUsds);
        console2.log("timestamp           ", block.timestamp);
        console2.log("ssr                 ", s.ssr());
        console2.log("chi                 ", uint256(s.chi()));
        console2.log("convertToAssets(1e18)", s.convertToAssets(1e18));
        console2.log("vault sUSDS shares  ", s.balanceOf(vault));
        console2.log("adapter getBalance  ", adapter.getBalance(usdc));
        console2.log("adapter principalOf ", adapter.principalOf(usdc));
        console2.log("adapter feeOwed     ", adapter.feeOwed(usdc));
        console2.log("vault USDC          ", IERC20(usdc).balanceOf(vault));
        console2.log("vault USDS dust     ", IERC20(usds).balanceOf(vault));
        console2.log("adapter USDC/USDS   ", IERC20(usdc).balanceOf(address(adapter)), IERC20(usds).balanceOf(address(adapter)));
        console2.log("pocket USDC         ", IERC20(usdc).balanceOf(_pocket()));
        console2.log("psm USDS            ", IERC20(usds).balanceOf(psm));
    }

    function _pocket() internal view returns (address) {
        return vm.parseJsonAddress(vm.readFile(BOOK), ".Pocket");
    }
}
