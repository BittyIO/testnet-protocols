// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

/**
 * @notice sUSDS's savings rate, as Sky's oracle on an L2 answers it: a fixed rate from the deployment on.
 * @dev    On an L2 the mainnet's figures are bridged in every so often. Nothing brings any here, so
 *         `chi` is worked out for now each time.
 */
contract TestRate {
    uint256 private constant RAY = 1e27;

    /// @notice Per second, in ray.
    uint256 public immutable ssr;
    uint256 public immutable since;

    constructor(uint256 ssr_, uint256 since_) {
        require(ssr_ >= RAY && ssr_ < RAY + 1e19 && since_ <= block.timestamp, "TestRate/invalid");
        ssr = ssr_;
        since = since_;
    }

    /// @notice USDS per sUSDS, in ray.
    function getConversionRate() public view returns (uint256 z) {
        uint256 x = ssr;
        uint256 n = block.timestamp - since;
        z = n % 2 == 0 ? RAY : x;
        for (n /= 2; n != 0; n /= 2) {
            x = (x * x + RAY / 2) / RAY;
            if (n % 2 != 0) z = (z * x + RAY / 2) / RAY;
        }
    }

    function getSUSDSData() external view returns (uint96, uint120, uint40) {
        return (uint96(ssr), uint120(getConversionRate()), uint40(block.timestamp));
    }
}
