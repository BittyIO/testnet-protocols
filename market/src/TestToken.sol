// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

interface ITestMarket {
    function owner() external view returns (address);
    function priceOf(address token) external view returns (uint256 usd8, uint256 updatedAt);
}

/**
 * @title  Bitty test token
 * @notice A stand-in on a testnet for a token or tokenized share of the mainnets, worth nothing. A minimal
 *         clone per token, made by {TestMarket}. Only the market and its owner mint.
 * @dev    It is its own price feed too, in Chainlink's shape: the guard reads a feed's `decimals()`, which
 *         here are the token's, so the answer is given in those.
 */
contract TestToken is ERC20 {
    ITestMarket public immutable market;
    string private _n;
    string private _s;
    uint8 private _d;

    error NotMarket();

    constructor() ERC20("", "") {
        market = ITestMarket(msg.sender);
    }

    function initialize(string calldata n, string calldata s, uint8 d) external {
        if (msg.sender != address(market) || _d != 0 || d == 0) revert NotMarket();
        (_n, _s, _d) = (n, s, d);
    }

    function name() public view override returns (string memory) {
        return _n;
    }

    function symbol() public view override returns (string memory) {
        return _s;
    }

    function decimals() public view override returns (uint8) {
        return _d;
    }

    function mint(address to, uint256 amount) external {
        if (msg.sender != address(market) && msg.sender != market.owner()) revert NotMarket();
        _mint(to, amount);
    }

    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        (uint256 usd8, uint256 at) = market.priceOf(address(this));
        return (uint80(at), int256(usd8 * 10 ** _d / 1e8), at, at, uint80(at));
    }
}
