// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

interface IVat {
    function deny(address) external;
    function init(bytes32) external;
    function file(bytes32, bytes32, uint256) external;
    function slip(bytes32, address, int256) external;
    function grab(bytes32, address, address, address, int256, int256) external;
}

interface IPsm {
    function ilk() external view returns (bytes32);
    function fill() external returns (uint256);
}

/**
 * @title  Joins a second LitePSM to Bitty's Sepolia Sky
 * @notice What DeploySkySepolia did for the first (Circle's USDC), for one that takes tUSDC. The Vat's
 *         ward (the DeploySkySepolia key) makes this a ward, then anyone runs it: it can do only this,
 *         once, and gives the role up at the end.
 */
contract SkyPsmSetup {
    uint256 private constant RAY = 1e27;
    uint256 private constant LINE = 10_000_000_000 * 1e45;

    IVat public immutable vat;
    IPsm public immutable psm;

    constructor(IVat vat_, IPsm psm_) {
        vat = vat_;
        psm = psm_;
    }

    function run() external {
        bytes32 ilk = psm.ilk();
        vat.init(ilk);
        vat.file(ilk, "spot", RAY);
        vat.file(ilk, "line", LINE);
        int256 vink = int256(type(uint256).max / RAY);
        vat.slip(ilk, address(psm), vink);
        vat.grab(ilk, address(psm), address(psm), address(0), vink, 0);
        psm.fill();
        vat.deny(address(this));
    }
}
