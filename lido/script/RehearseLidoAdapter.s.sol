// SPDX-License-Identifier: AGPL-3.0-only
pragma solidity ^0.8.20;

import {Script, console2} from "forge-std/Script.sol";

interface IAdapter {
    function initialize(address owner) external;
    function deposit(address asset, uint256 amount) external;
    function withdraw(address asset, uint256 amount, address recipient) external returns (uint256);
    function claimWithdrawals(uint256[] memory ids) external;
    function getPendingWithdrawalIds() external view returns (uint256[] memory);
    function getBalance(address asset) external view returns (uint256);
    function feeOwed(address asset) external view returns (uint256);
}

interface IERC20Like {
    function balanceOf(address) external view returns (uint256);
    function approve(address, uint256) external returns (bool);
}

interface IWETH is IERC20Like {
    function deposit() external payable;
}

/**
 * Fork-only: protocol-store's real LidoV2Protocol, as compiled there, on the Lido this project
 * deployed. The deployer plays the vault (it owns the adapter proxy and holds the stETH). Oracle
 * reports between phases come from `lido/run.sh report`, the same script Sepolia uses.
 *
 *   PHASE=deploy|deposit|withdraw|claim forge script script/RehearseLidoAdapter.s.sol \
 *     --rpc-url fork --unlocked --sender <deployer> --broadcast
 */
contract RehearseLidoAdapter is Script {
    address constant WETH = 0x7b79995e5f793A07Bc00c21412e50Ecae098E7f9;
    string constant OUT = "../lib/protocol-store/out/";

    function run() external {
        require(block.chainid == 11155111, "Sepolia fork only");
        string memory json = vm.readFile("../lido-core/deployed-sepolia-bitty.json");
        address stETH = vm.parseJsonAddress(json, ".['app:lido'].proxy.address");
        address wq = vm.parseJsonAddress(json, ".withdrawalQueueERC721.proxy.address");
        string memory phase = vm.envString("PHASE");
        address me = msg.sender;

        vm.startBroadcast();
        if (_is(phase, "deploy")) {
            address impl = vm.deployCode(string.concat(OUT, "LidoV2Protocol.sol/LidoV2Protocol.json"), abi.encode(stETH, wq, WETH));
            address proxy = vm.deployCode(
                string.concat(OUT, "ERC1967Proxy.sol/ERC1967Proxy.json"),
                abi.encode(impl, abi.encodeCall(IAdapter.initialize, (me)))
            );
            console2.log("adapter", proxy);
        } else {
            IAdapter a = IAdapter(vm.envAddress("ADAPTER"));
            if (_is(phase, "deposit")) {
                IWETH(WETH).deposit{value: 1 ether}();
                IWETH(WETH).approve(address(a), 1 ether);
                a.deposit(WETH, 1 ether);
            } else if (_is(phase, "withdraw")) {
                IERC20Like(stETH).approve(address(a), type(uint256).max);
                a.withdraw(WETH, type(uint256).max, me);
            } else if (_is(phase, "claim")) {
                uint256 before = IERC20Like(WETH).balanceOf(me);
                a.claimWithdrawals(a.getPendingWithdrawalIds());
                console2.log("WETH claimed", IERC20Like(WETH).balanceOf(me) - before);
            }
        }
        vm.stopBroadcast();

        if (!_is(phase, "deploy")) {
            IAdapter a = IAdapter(vm.envAddress("ADAPTER"));
            console2.log("stETH held", IERC20Like(stETH).balanceOf(me));
            console2.log("adapter getBalance", a.getBalance(WETH));
            console2.log("fee owed", a.feeOwed(WETH));
            console2.log("pending requests", a.getPendingWithdrawalIds().length);
        }
    }

    function _is(string memory a, string memory b) private pure returns (bool) {
        return keccak256(bytes(a)) == keccak256(bytes(b));
    }
}
