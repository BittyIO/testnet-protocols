// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {TestStETH} from "../src/TestStETH.sol";
import {TestWithdrawalQueue} from "../src/TestWithdrawalQueue.sol";

contract TestLidoTest is Test {
    TestWithdrawalQueue q;
    TestStETH st;
    address a = makeAddr("a");
    address b = makeAddr("b");

    function setUp() public {
        q = new TestWithdrawalQueue{value: 1e14}();
        st = q.STETH();
        vm.deal(a, 10 ether);
        vm.deal(b, 10 ether);
        (bool ok,) = address(st).call{value: 1 ether}("");
        assertTrue(ok);
    }

    function _stake(address who, uint256 n) internal {
        vm.prank(who);
        st.submit{value: n}(address(0));
    }

    function _ask(address who, uint256 n) internal returns (uint256) {
        uint256[] memory x = new uint256[](1);
        x[0] = n;
        vm.startPrank(who);
        st.approve(address(q), n);
        x = q.requestWithdrawals(x, address(0));
        vm.stopPrank();
        return x[0];
    }

    function test_interestAndWithdrawal() public {
        _stake(a, 1 ether);
        assertApproxEqAbs(st.balanceOf(a), 1 ether, 2);
        vm.warp(block.timestamp + 365 days);
        assertApproxEqAbs(st.balanceOf(a), 1.03 ether, 2);
        _stake(b, 2 ether);
        assertApproxEqAbs(st.balanceOf(b), 2 ether, 2);
        assertApproxEqAbs(st.balanceOf(a), 1.03 ether, 3);

        uint256 id = _ask(a, st.balanceOf(a));
        assertLe(st.balanceOf(a), 2);
        assertEq(q.getWithdrawalRequests(a).length, 1);
        vm.startPrank(a);
        vm.expectRevert();
        q.claimWithdrawal(id);
        vm.warp(block.timestamp + 5 minutes);
        uint256 had = a.balance;
        q.claimWithdrawal(id);
        assertApproxEqAbs(a.balance - had, 1.03 ether, 4);
        vm.expectRevert();
        q.claimWithdrawal(id);
        vm.stopPrank();
        assertEq(q.getWithdrawalRequests(a).length, 0);
        assertEq(address(q).balance, 0);
    }

    function test_onlyTheOwnerClaims() public {
        _stake(a, 1 ether);
        uint256 id = _ask(a, 0.5 ether);
        vm.warp(block.timestamp + 5 minutes);
        vm.prank(b);
        vm.expectRevert();
        q.claimWithdrawal(id);
        vm.expectRevert();
        st.redeem(1);
    }

    /// The interest stops when the spare ETH is gone, and everyone can still leave whole.
    function test_neverOwesMoreThanItHas() public {
        _stake(a, 5 ether);
        _stake(b, 5 ether);
        vm.warp(block.timestamp + 20 * 365 days);
        assertEq(st.getTotalPooledEther(), address(st).balance);
        _ask(a, st.balanceOf(a));
        _ask(b, st.balanceOf(b));
        vm.warp(block.timestamp + 5 minutes);
        vm.prank(a);
        q.claimWithdrawal(1);
        vm.prank(b);
        q.claimWithdrawal(2);
        assertGt(a.balance, 10.4 ether);
        assertApproxEqAbs(a.balance, b.balance, 10);
    }

    function testFuzz_backed(uint96 x, uint96 y, uint32 t) public {
        uint256 n = bound(x, 1e6, 5 ether);
        uint256 m = bound(y, 1e6, 5 ether);
        _stake(a, n);
        vm.warp(block.timestamp + t);
        _stake(b, m);
        assertLe(st.balanceOf(b), m + 1);
        uint256 id = _ask(a, st.balanceOf(a));
        assertGe(address(st).balance, st.getTotalPooledEther());
        vm.warp(block.timestamp + 5 minutes);
        vm.prank(a);
        q.claimWithdrawal(id);
        assertGe(a.balance + 100, 10 ether);
    }
}
