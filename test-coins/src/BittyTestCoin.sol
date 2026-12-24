// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Ownable, Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";

/**
 * @title  Bitty test coin
 * @notice A dollar for testnets, worth nothing. Only its owner mints, unlike the public faucet coins:
 *         anyone could mint those without end and trade them for the ETH in our test pools.
 */
contract BittyTestCoin is ERC20, Ownable2Step {
    constructor(string memory name_, string memory symbol_, address owner_) ERC20(name_, symbol_) Ownable(owner_) {}

    function decimals() public pure override returns (uint8) {
        return 6;
    }

    function mint(address to, uint256 amount) external onlyOwner {
        _mint(to, amount);
    }
}
