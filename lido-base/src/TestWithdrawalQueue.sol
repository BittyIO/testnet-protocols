// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {TestStETH} from "./TestStETH.sol";

/**
 * @title  A stand-in for Lido's withdrawal queue on Base Sepolia
 * @notice Lido's takes days and an oracle; here a request is ready after five minutes, by itself. Its
 *         ETH is set aside when it is made and earns nothing after. No NFT.
 */
contract TestWithdrawalQueue {
    struct WithdrawalRequestStatus {
        uint256 amountOfStETH;
        uint256 amountOfShares;
        address owner;
        uint256 timestamp;
        bool isFinalized;
        bool isClaimed;
    }

    struct Request {
        uint256 amount;
        uint256 shares;
        address owner;
        uint40 at;
        bool claimed;
    }

    uint256 public constant WAIT = 5 minutes;
    uint256 public constant MIN_STETH_WITHDRAWAL_AMOUNT = 100;
    uint256 public constant MAX_STETH_WITHDRAWAL_AMOUNT = 1000 ether;

    TestStETH public immutable STETH;

    uint256 public getLastRequestId;
    mapping(uint256 => Request) private _requests;
    mapping(address => uint256[]) private _open;

    event WithdrawalRequested(
        uint256 indexed requestId, address indexed requestor, address indexed owner, uint256 amountOfStETH, uint256 amountOfShares
    );
    event WithdrawalClaimed(uint256 indexed requestId, address indexed owner, address indexed receiver, uint256 amountOfETH);

    error RequestAmountTooSmall(uint256 amount);
    error RequestAmountTooLarge(uint256 amount);
    error InvalidRequestId(uint256 requestId);
    error NotOwner(address sender, address owner);
    error RequestNotFoundOrNotFinalized(uint256 requestId);
    error RequestAlreadyClaimed(uint256 requestId);
    error CantSendValueRecipientMayHaveReverted();

    /// @dev Makes its stETH, so that each names the other for good. What is sent is stETH's seed.
    constructor() payable {
        STETH = new TestStETH{value: msg.value}(address(this));
    }

    receive() external payable {
        require(msg.sender == address(STETH), "only stETH");
    }

    function requestWithdrawals(uint256[] calldata amounts, address owner) external returns (uint256[] memory ids) {
        if (owner == address(0)) owner = msg.sender;
        ids = new uint256[](amounts.length);
        for (uint256 i; i < amounts.length; i++) {
            uint256 amount = amounts[i];
            if (amount < MIN_STETH_WITHDRAWAL_AMOUNT) revert RequestAmountTooSmall(amount);
            if (amount > MAX_STETH_WITHDRAWAL_AMOUNT) revert RequestAmountTooLarge(amount);
            uint256 before = STETH.sharesOf(address(this));
            STETH.transferFrom(msg.sender, address(this), amount);
            uint256 shares = STETH.sharesOf(address(this)) - before;
            uint256 out = STETH.redeem(shares);
            uint256 id = ++getLastRequestId;
            _requests[id] = Request(out, shares, owner, uint40(block.timestamp), false);
            _open[owner].push(id);
            ids[i] = id;
            emit WithdrawalRequested(id, msg.sender, owner, out, shares);
        }
    }

    /// @notice The requests of `owner` not claimed yet, oldest first.
    function getWithdrawalRequests(address owner) external view returns (uint256[] memory) {
        return _open[owner];
    }

    function getWithdrawalStatus(uint256[] calldata ids) external view returns (WithdrawalRequestStatus[] memory out) {
        out = new WithdrawalRequestStatus[](ids.length);
        for (uint256 i; i < ids.length; i++) {
            Request memory r = _requests[ids[i]];
            if (r.owner == address(0)) revert InvalidRequestId(ids[i]);
            out[i] = WithdrawalRequestStatus(r.amount, r.shares, r.owner, r.at, block.timestamp >= r.at + WAIT, r.claimed);
        }
    }

    function claimWithdrawal(uint256 id) external {
        Request storage r = _requests[id];
        if (r.owner == address(0) || block.timestamp < r.at + WAIT) revert RequestNotFoundOrNotFinalized(id);
        if (r.claimed) revert RequestAlreadyClaimed(id);
        if (r.owner != msg.sender) revert NotOwner(msg.sender, r.owner);
        r.claimed = true;
        uint256[] storage open = _open[msg.sender];
        uint256 i;
        while (open[i] != id) i++;
        for (; i + 1 < open.length; i++) open[i] = open[i + 1];
        open.pop();
        emit WithdrawalClaimed(id, msg.sender, msg.sender, r.amount);
        (bool ok,) = msg.sender.call{value: r.amount}("");
        if (!ok) revert CantSendValueRecipientMayHaveReverted();
    }
}
