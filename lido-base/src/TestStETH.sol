// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

/**
 * @title  A stand-in for Lido's stETH on Base Sepolia
 * @notice Lido stakes on Ethereum only, so this is not Lido's code: it answers the calls our Lido adapter
 *         and apps make as Lido's does (balances that grow, kept as shares), and looks after itself.
 *         The interest is a fixed rate paid out of the spare ETH here, and stops when that runs out:
 *         every stETH is always backed. Anyone may send ETH to add to the spare.
 */
contract TestStETH {
    string public constant name = "Liquid staked Ether 2.0";
    string public constant symbol = "stETH";
    uint8 public constant decimals = 18;

    /// @notice Interest a year, in basis points.
    uint256 public constant RATE_BPS = 300;

    address public immutable queue;

    uint256 private _shares;
    uint256 private _pooled;
    uint256 private _at;
    mapping(address => uint256) public sharesOf;
    mapping(address => mapping(address => uint256)) public allowance;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event TransferShares(address indexed from, address indexed to, uint256 sharesValue);
    event Approval(address indexed owner, address indexed spender, uint256 value);
    event Submitted(address indexed sender, uint256 amount, address referral);

    /// @param queue_ The withdrawal queue. What is sent here is staked for nobody, so shares never run out.
    constructor(address queue_) payable {
        require(queue_ != address(0) && msg.value >= 1e12, "TestStETH: seed");
        queue = queue_;
        _pooled = msg.value;
        _at = block.timestamp;
        _mint(address(0xdead), msg.value, msg.value);
    }

    receive() external payable {}

    // ── Reads ──────────────────────────────────────────────────────────────────────────────────

    function getTotalPooledEther() public view returns (uint256) {
        return _pooledWith(address(this).balance);
    }

    function _pooledWith(uint256 backing) private view returns (uint256) {
        uint256 grown = _pooled + _pooled * RATE_BPS * (block.timestamp - _at) / (10_000 * 365 days);
        return grown < backing ? grown : backing;
    }

    function getTotalShares() external view returns (uint256) {
        return _shares;
    }

    function totalSupply() external view returns (uint256) {
        return getTotalPooledEther();
    }

    function getPooledEthByShares(uint256 shares) public view returns (uint256) {
        return shares * getTotalPooledEther() / _shares;
    }

    function getSharesByPooledEth(uint256 amount) public view returns (uint256) {
        return amount * _shares / getTotalPooledEther();
    }

    function balanceOf(address who) external view returns (uint256) {
        return getPooledEthByShares(sharesOf[who]);
    }

    // ── Staking ────────────────────────────────────────────────────────────────────────────────

    function submit(address referral) external payable returns (uint256 shares) {
        require(msg.value != 0, "ZERO_DEPOSIT");
        uint256 pooled = _pooledWith(address(this).balance - msg.value);
        shares = msg.value * _shares / pooled;
        require(shares != 0, "ZERO_DEPOSIT");
        _pooled = pooled + msg.value;
        _at = block.timestamp;
        _mint(msg.sender, shares, msg.value);
        emit Submitted(msg.sender, msg.value, referral);
    }

    /// @notice The queue's own stETH turned into ETH, sent to it.
    function redeem(uint256 shares) external returns (uint256 amount) {
        require(msg.sender == queue, "APP_AUTH_FAILED");
        uint256 pooled = getTotalPooledEther();
        amount = shares * pooled / _shares;
        sharesOf[queue] -= shares;
        _shares -= shares;
        _pooled = pooled - amount;
        _at = block.timestamp;
        emit Transfer(queue, address(0), amount);
        emit TransferShares(queue, address(0), shares);
        (bool ok,) = queue.call{value: amount}("");
        require(ok, "ETH_TRANSFER_FAILED");
    }

    // ── The token ──────────────────────────────────────────────────────────────────────────────

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) {
            require(allowed >= amount, "ALLOWANCE_EXCEEDED");
            allowance[from][msg.sender] = allowed - amount;
        }
        _transfer(from, to, amount);
        return true;
    }

    function _transfer(address from, address to, uint256 amount) private {
        require(to != address(0) && to != address(this), "TRANSFER_TO_WRONG_ADDRESS");
        uint256 shares = getSharesByPooledEth(amount);
        require(sharesOf[from] >= shares, "BALANCE_EXCEEDED");
        sharesOf[from] -= shares;
        sharesOf[to] += shares;
        emit Transfer(from, to, amount);
        emit TransferShares(from, to, shares);
    }

    function _mint(address to, uint256 shares, uint256 amount) private {
        _shares += shares;
        sharesOf[to] += shares;
        emit Transfer(address(0), to, amount);
        emit TransferShares(address(0), to, shares);
    }
}
