// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {TestMarket, PoolKey, SwapParams, IPoolManager} from "../src/TestMarket.sol";
import {TestToken} from "../src/TestToken.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

interface ICoin {
    function mint(address, uint256) external;
}

interface IQuoter {
    struct Q {
        PoolKey key;
        bool zeroForOne;
        uint128 exactAmount;
        bytes hookData;
    }

    function quoteExactInputSingle(Q memory q) external returns (uint256 out, uint256 gas);
}

/// Against the real Uniswap v4 of each testnet: MARKET_NET=sepolia|base-sepolia.
contract TestMarketTest is Test {
    address constant DOLLAR = 0xEDa57f3871A2B416dcd2fCF1aE165B5216B715f7;
    address constant OWNER = 0xc634Db736e154956f3aFAda1F5d5961461A8648B;
    TestMarket m;
    IQuoter quoter;

    function setUp() public {
        bool base = keccak256(bytes(vm.envOr("MARKET_NET", string("sepolia")))) == keccak256("base-sepolia");
        vm.createSelectFork(
            base ? "https://base-sepolia-rpc.publicnode.com" : "https://ethereum-sepolia-rpc.publicnode.com"
        );
        quoter = IQuoter(
            base ? 0x4A6513c898fe1B2d0E78d3b0e0A4a151589B1cBa : 0x61B3f2011A92d183C7dbaDBdA940a7555Ccf9227
        );
        m = new TestMarket(OWNER);
        vm.startPrank(OWNER);
        m.start(
            base ? 0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408 : 0xE03A1074c86CFeDd5C142C4F04F1a1536e203543, DOLLAR
        );
        ICoin(DOLLAR).mint(address(m), 1e18);
    }

    function _quote(address token, bool buy, uint128 amount) private returns (uint256 out) {
        PoolKey memory k = m.keyOf(token);
        (out,) = quoter.quoteExactInputSingle(IQuoter.Q(k, (k.currency0 == DOLLAR) == buy, amount, ""));
    }

    function _create(string memory symbol, uint8 d, uint64 price) private returns (address) {
        TestMarket.New[] memory n = new TestMarket.New[](1);
        n[0] = TestMarket.New(symbol, symbol, d, price);
        m.create(n, 10_000_000e6);
        return m.tokenFor(symbol);
    }

    function _try(string memory symbol, uint8 d, uint64 price, uint64 next) private {
        address t = _create(symbol, d, price);
        assertEq(IERC20(t).totalSupply() > 0, true);
        uint256 one = 10 ** d;
        assertApproxEqRel(_quote(t, true, 1000e6), 1000e8 * one / price, 0.001e18);
        address[] memory a = new address[](1);
        uint64[] memory p = new uint64[](1);
        (a[0], p[0]) = (t, next);
        m.setPrices(a, p);
        assertApproxEqRel(_quote(t, true, 1000e6), 1000e8 * one / next, 0.001e18);
        assertApproxEqRel(_quote(t, false, uint128(1000e8 * one / next)), 1000e6, 0.001e18);
        p[0] = price;
        m.setPrices(a, p);
        assertApproxEqRel(_quote(t, true, 1000e6), 1000e8 * one / price, 0.001e18);
        (, int256 answer,, uint256 at,) = TestToken(t).latestRoundData();
        assertEq(uint256(answer), uint256(price) * one / 1e8);
        assertEq(at, block.timestamp);
    }

    function test_followsThePrice() public {
        // Several, so that some sort before the dollar and some after it.
        _try("tNVDA", 18, 180.5e8, 260e8);
        _try("tARB", 18, 0.21e8, 0.05e8);
        _try("tWBTC", 8, 87_000e8, 120_000e8);
        _try("tXAUt", 6, 4_400e8, 3_000e8);
        _try("tENA", 18, 0.2e8, 1.5e8);
        _try("tMETA", 18, 650e8, 700e8);
    }

    function test_onlyTheOwner() public {
        address t = _create("tA", 18, 1e8);
        vm.expectRevert();
        TestToken(t).initialize("b", "b", 6);
        TestToken(t).mint(OWNER, 1);
        vm.stopPrank();
        vm.expectRevert();
        TestToken(t).mint(address(this), 1);
        vm.expectRevert();
        m.fund(t, -10, 10, 1);
        vm.expectRevert();
        m.withdraw(DOLLAR, address(this), 1);
        vm.expectRevert();
        m.unlockCallback("");
        vm.expectRevert();
        m.setPrices(new address[](0), new uint64[](0));
        vm.expectRevert();
        m.create(new TestMarket.New[](0), 1);
        TestToken code = TestToken(m.tokenCode());
        vm.expectRevert();
        code.initialize("x", "x", 18);
    }
}
