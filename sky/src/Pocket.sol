// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity 0.8.21;

interface ApproveLike {
    function approve(address, uint256) external returns (bool);
}

// Stand-in for mainnet's pocket (an external custody address): the LitePSM parks every gem here and
// pulls it back with transferFrom, so all the pocket must do is hold the gem and grant that allowance.
// The PSM's address only exists after the pocket's, hence a ward-gated approve instead of a constructor one.
contract Pocket {
    mapping(address => uint256) public wards;

    event Rely(address indexed usr);
    event Deny(address indexed usr);

    constructor() {
        wards[msg.sender] = 1;
        emit Rely(msg.sender);
    }

    modifier auth() {
        require(wards[msg.sender] == 1, "Pocket/not-authorized");
        _;
    }

    function rely(address usr) external auth {
        wards[usr] = 1;
        emit Rely(usr);
    }

    function deny(address usr) external auth {
        wards[usr] = 0;
        emit Deny(usr);
    }

    function hope(address gem, address spender) external auth {
        require(ApproveLike(gem).approve(spender, type(uint256).max), "Pocket/approve-failed");
    }
}
