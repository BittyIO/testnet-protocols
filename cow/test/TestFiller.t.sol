// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {TestFiller} from "../src/bitty/TestFiller.sol";

interface ICoin {
    function balanceOf(address) external view returns (uint256);
    function approve(address, uint256) external returns (bool);
}

/// Against the real pools of each testnet: COW_NET=sepolia|base-sepolia.
contract TestFillerTest is Test {
    address constant MARKET = 0x8e11C2DB4A9D17A6F83ef3e1b966aa072E7082d1;
    address constant USDC = 0xEDa57f3871A2B416dcd2fCF1aE165B5216B715f7;
    address constant USDT = 0x7ddbc19aBF92078322eBEc304F470fe150436558;
    address weth;
    TestFiller f;

    function setUp() public {
        bool base = keccak256(bytes(vm.envOr("COW_NET", string("sepolia")))) == keccak256("base-sepolia");
        vm.createSelectFork(
            base ? "https://base-sepolia-rpc.publicnode.com" : "https://ethereum-sepolia-rpc.publicnode.com"
        );
        weth = base ? 0x4200000000000000000000000000000000000006 : 0x7b79995e5f793A07Bc00c21412e50Ecae098E7f9;
        f = new TestFiller(MARKET);
        address[2] memory coins = [USDC, USDT];
        for (uint256 i; i < 2; i++) {
            deal(coins[i], address(this), 1000e6);
            ICoin(coins[i]).approve(address(f), type(uint256).max);
        }
    }

    function _in(address sell, address buy, uint256 amount) private {
        uint256 want = f.quote(sell, buy, amount, false);
        (uint256 a, uint256 b) = (ICoin(sell).balanceOf(address(this)), ICoin(buy).balanceOf(address(this)));
        assertEq(f.swapIn(sell, buy, amount, want), want);
        assertEq(a - ICoin(sell).balanceOf(address(this)), amount);
        assertEq(ICoin(buy).balanceOf(address(this)) - b, want);
    }

    function test_sellExactly() public {
        _in(USDC, weth, 20e6);
        _in(USDT, weth, 20e6); // two pools
    }

    function test_buyExactly() public {
        uint256 cost = f.quote(USDT, weth, 1e15, true);
        (uint256 a, uint256 b) = (ICoin(USDT).balanceOf(address(this)), ICoin(weth).balanceOf(address(this)));
        assertEq(f.swapOut(USDT, weth, 1e15, cost), cost);
        assertEq(a - ICoin(USDT).balanceOf(address(this)), cost);
        assertEq(ICoin(weth).balanceOf(address(this)) - b, 1e15);
    }

    function test_limits() public {
        uint256 want = f.quote(USDC, weth, 20e6, false);
        vm.expectRevert(abi.encodeWithSelector(TestFiller.OverLimit.selector, want));
        f.swapIn(USDC, weth, 20e6, want + 1);
        uint256 cost = f.quote(USDC, weth, 1e15, true);
        vm.expectRevert(abi.encodeWithSelector(TestFiller.OverLimit.selector, cost));
        f.swapOut(USDC, weth, 1e15, cost - 1);
    }

    function test_noPool() public {
        vm.expectRevert(TestFiller.TooLittleLiquidity.selector);
        f.quote(USDC, address(0xBEEF), 1e6, false);
    }

    function test_onlyTheManagerCallsBack() public {
        vm.expectRevert(TestFiller.NotManager.selector);
        f.unlockCallback("");
    }
}
