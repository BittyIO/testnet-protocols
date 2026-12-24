// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {BittyTestCoin} from "../src/BittyTestCoin.sol";

contract BittyTestCoinTest is Test {
    address owner = makeAddr("owner");
    BittyTestCoin coin;

    function setUp() public {
        coin = new BittyTestCoin("Test USDC", "tUSDC", owner);
    }

    function test_isADollarCoinWithSixDecimals() public view {
        assertEq(coin.name(), "Test USDC");
        assertEq(coin.symbol(), "tUSDC");
        assertEq(coin.decimals(), 6);
        assertEq(coin.totalSupply(), 0);
        assertEq(coin.owner(), owner);
    }

    function test_ownerMints() public {
        vm.prank(owner);
        coin.mint(address(1), 5e6);
        assertEq(coin.balanceOf(address(1)), 5e6);
    }

    function testFuzz_nobodyElseMints(address who) public {
        vm.assume(who != owner);
        vm.prank(who);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, who));
        coin.mint(who, 1);
    }

    function test_newOwnerHasToAccept() public {
        address next = makeAddr("next");
        vm.prank(owner);
        coin.transferOwnership(next);
        assertEq(coin.owner(), owner);
        vm.prank(next);
        coin.acceptOwnership();
        vm.prank(next);
        coin.mint(next, 1);
        assertEq(coin.totalSupply(), 1);
    }
}
