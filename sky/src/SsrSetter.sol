// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.21;

interface SUsdsLike {
    function drip() external returns (uint256);
    function file(bytes32, uint256) external;
    function deny(address) external;
}

// SUsds.file("ssr") requires rho == block.timestamp, so drip and file must share one transaction; on
// mainnet the governance spell gives that atomicity, here this contract does. It is relied on sUSDS only
// for the call and drops its own ward before returning, and only its owner may use that window, so nobody
// can front-run the rely with a rate of their own.
contract SsrSetter {
    address public immutable owner;

    constructor() {
        owner = msg.sender;
    }

    function set(address sUsds, uint256 ssr) external {
        require(msg.sender == owner, "SsrSetter/not-owner");
        SUsdsLike(sUsds).drip();
        SUsdsLike(sUsds).file("ssr", ssr);
        SUsdsLike(sUsds).deny(address(this));
    }
}
