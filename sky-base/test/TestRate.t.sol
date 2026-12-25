// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {TestRate} from "../src/TestRate.sol";
import {SkyTestToken} from "../src/SkyTestToken.sol";
import {PSM3} from "../src/spark/PSM3.sol";

contract TestRateTest is Test {
    uint256 constant SSR = 1000000001547125957863212448;

    function test_aYear() public {
        TestRate r = new TestRate(SSR, block.timestamp);
        assertEq(r.getConversionRate(), 1e27);
        vm.warp(block.timestamp + 365 days);
        assertApproxEqRel(r.getConversionRate(), 1.05e27, 1e12);
        (uint96 ssr, uint120 chi, uint40 rho) = r.getSUSDSData();
        assertEq(ssr, SSR);
        assertEq(chi, r.getConversionRate());
        assertEq(rho, block.timestamp);
    }

    function test_thePsmPaysTheInterest() public {
        SkyTestToken usdc = new SkyTestToken("USDC", "USDC", address(this));
        SkyTestToken usds = new SkyTestToken("USDS", "USDS", address(this));
        SkyTestToken susds = new SkyTestToken("sUSDS", "sUSDS", address(this));
        PSM3 psm = new PSM3(address(this), address(usdc), address(usds), address(susds), address(new TestRate(SSR, block.timestamp)));
        for (uint256 i; i < 2; i++) {
            SkyTestToken t = i == 0 ? usdc : susds;
            t.mint(address(this), 2000e18);
            t.approve(address(psm), type(uint256).max);
            psm.deposit(address(t), address(this), 1000e18);
        }
        uint256 shares = psm.swapExactIn(address(usdc), address(susds), 100e18, 0, address(this), 0);
        vm.warp(block.timestamp + 365 days);
        assertApproxEqRel(psm.swapExactIn(address(susds), address(usdc), shares, 0, address(this), 0), 105e18, 1e12);
    }
}
