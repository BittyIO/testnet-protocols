// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable, Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {TestToken} from "./TestToken.sol";

struct PoolKey {
    address currency0;
    address currency1;
    uint24 fee;
    int24 tickSpacing;
    address hooks;
}

struct ModifyLiquidityParams {
    int24 tickLower;
    int24 tickUpper;
    int256 liquidityDelta;
    bytes32 salt;
}

struct SwapParams {
    bool zeroForOne;
    int256 amountSpecified;
    uint160 sqrtPriceLimitX96;
}

/// @dev What is used of Uniswap v4's PoolManager.
interface IPoolManager {
    function initialize(PoolKey memory key, uint160 sqrtPriceX96) external returns (int24);
    function unlock(bytes calldata data) external returns (bytes memory);
    function modifyLiquidity(PoolKey memory key, ModifyLiquidityParams memory p, bytes calldata hookData)
        external
        returns (int256 delta, int256 fees);
    function swap(PoolKey memory key, SwapParams memory p, bytes calldata hookData) external returns (int256 delta);
    function sync(address currency) external;
    function settle() external payable returns (uint256);
    function take(address currency, address to, uint256 amount) external;
    function extsload(bytes32 slot) external view returns (bytes32);
}

/**
 * @title  Bitty test market
 * @notice The tokens, tokenized shares and funds of the mainnets on a testnet, each with a Uniswap v4 pool
 *         against our test USDC that this contract keeps at the price its owner reports. The pools are real
 *         ones; only the tokens, and the money in them, are ours.
 * @dev    At the same address on every chain (CREATE2, only the owner in the constructor), and so are the
 *         tokens it makes. Pools are 0.01%, spacing 1, without a hook: the first ones the app looks at.
 */
contract TestMarket is Ownable2Step {
    using SafeERC20 for IERC20;

    struct Listing {
        uint64 price; // dollars per whole token, 8 decimals
        uint48 updatedAt;
        uint8 decimals;
        bool ours; // made here, so minted as needed; otherwise what this contract holds is all there is
    }

    struct New {
        string name;
        string symbol;
        uint8 decimals;
        uint64 price;
    }

    int24 private constant MAX_TICK = 887272;
    uint24 public constant FEE = 100;
    int24 public constant SPACING = 1;
    uint160 private constant MIN_SQRT = 4295128739 + 1;
    uint160 private constant MAX_SQRT = 1461446703485210103287273052203988822378723970342 - 1;
    bytes32 private constant POOLS_SLOT = bytes32(uint256(6));

    address public immutable tokenCode;
    IPoolManager public manager;
    address public dollar;
    address[] public tokens;
    mapping(address => Listing) public listings;

    event Listed(address indexed token, string symbol);
    event Priced(address indexed token, uint256 price);

    error AlreadySet();
    error NotListed(address token);
    error NotManager();
    error BadPrice();

    constructor(address owner_) Ownable(owner_) {
        tokenCode = address(new TestToken());
    }

    /// @notice The chain's PoolManager and the dollar (6 decimals) everything is priced in. Once.
    function start(address manager_, address dollar_) external onlyOwner {
        if (address(manager) != address(0)) revert AlreadySet();
        manager = IPoolManager(manager_);
        dollar = dollar_;
    }

    function count() external view returns (uint256) {
        return tokens.length;
    }

    function priceOf(address token) external view returns (uint256, uint256) {
        Listing storage l = listings[token];
        return (l.price, l.updatedAt);
    }

    /// @notice The address of the token made for `symbol`, before or after it is.
    function tokenFor(string memory symbol) public view returns (address) {
        return Clones.predictDeterministicAddress(tokenCode, keccak256(bytes(symbol)));
    }

    /// @notice Make tokens, each with a pool at its price holding `dollars` of money either side, over every price.
    function create(New[] calldata all, uint256 dollars) external onlyOwner {
        for (uint256 i; i < all.length; i++) {
            New calldata n = all[i];
            address token = Clones.cloneDeterministic(tokenCode, keccak256(bytes(n.symbol)));
            TestToken(token).initialize(n.name, n.symbol, n.decimals);
            _list(token, n.decimals, true, n.price);
            uint256 root = sqrtOf(token, n.price);
            uint256 liquidity = token < dollar ? (dollars << 96) / root : (dollars * root) >> 96;
            manager.unlock(abi.encode(token, true, abi.encode(-MAX_TICK, MAX_TICK, int256(liquidity))));
            emit Listed(token, n.symbol);
        }
    }

    /// @notice A pool for a token that is not made here, WETH or our test USDT, with what is sent to this contract.
    function list(address token, uint8 decimals, uint64 price) external onlyOwner {
        if (listings[token].price != 0) revert AlreadySet();
        _list(token, decimals, false, price);
        emit Listed(token, "");
    }

    function _list(address token, uint8 decimals, bool ours, uint64 price) private {
        if (price == 0) revert BadPrice();
        listings[token] = Listing(price, uint48(block.timestamp), decimals, ours);
        tokens.push(token);
        // Someone may have made the pool first, at any price: {setPrices} puts that right.
        try manager.initialize(keyOf(token), sqrtOf(token, price)) {} catch {}
    }

    /// @notice Put money in a pool (or take it out, below zero), between two ticks.
    function fund(address token, int24 lower, int24 upper, int256 liquidity) external onlyOwner {
        manager.unlock(abi.encode(token, true, abi.encode(lower, upper, liquidity)));
    }

    /// @notice Report prices, and trade each pool to its own.
    function setPrices(address[] calldata which, uint64[] calldata prices) external onlyOwner {
        for (uint256 i; i < which.length; i++) {
            Listing storage l = listings[which[i]];
            if (l.price == 0) revert NotListed(which[i]);
            if (prices[i] == 0) revert BadPrice();
            (l.price, l.updatedAt) = (prices[i], uint48(block.timestamp));
            emit Priced(which[i], prices[i]);
            manager.unlock(abi.encode(which[i], false, ""));
        }
    }

    /// @notice Take anything out of this contract.
    function withdraw(address token, address to, uint256 amount) external onlyOwner {
        IERC20(token).safeTransfer(to, amount);
    }

    function keyOf(address token) public view returns (PoolKey memory) {
        (address a, address b) = token < dollar ? (token, dollar) : (dollar, token);
        return PoolKey(a, b, FEE, SPACING, address(0));
    }

    /// @notice A pool's own price, as Uniswap keeps it.
    function sqrtNow(address token) public view returns (uint160) {
        bytes32 id = keccak256(abi.encode(keyOf(token)));
        return uint160(uint256(manager.extsload(keccak256(abi.encode(id, POOLS_SLOT)))));
    }

    /// @notice `price` as Uniswap keeps it: the root of the smallest units of token1 for one of token0.
    function sqrtOf(address token, uint64 price) public view returns (uint160) {
        uint256 scale = 10 ** (uint256(listings[token].decimals) + 2); // 8 decimals of price less the dollar's 6
        uint256 ratio =
            token < dollar ? (uint256(price) << 192) / scale : Math.mulDiv(scale, 1 << 192, uint256(price));
        return uint160(Math.sqrt(ratio));
    }

    function unlockCallback(bytes calldata data) external returns (bytes memory) {
        if (msg.sender != address(manager)) revert NotManager();
        (address token, bool funding, bytes memory more) = abi.decode(data, (address, bool, bytes));
        PoolKey memory key = keyOf(token);
        int256 delta;
        if (funding) {
            (int24 lower, int24 upper, int256 liquidity) = abi.decode(more, (int24, int24, int256));
            (delta,) = manager.modifyLiquidity(key, ModifyLiquidityParams(lower, upper, liquidity, 0), "");
        } else {
            uint160 target = sqrtOf(token, listings[token].price);
            uint160 now_ = sqrtNow(token);
            if (now_ == target || target < MIN_SQRT || target > MAX_SQRT) return "";
            bool zeroForOne = now_ > target;
            address pay = zeroForOne ? key.currency0 : key.currency1;
            // The swap stops at the target; this is only the most it may cost.
            uint256 most = listings[pay].ours ? uint256(uint128(type(int128).max)) : _held(pay);
            if (most > uint128(type(int128).max)) most = uint128(type(int128).max);
            if (most == 0) return "";
            delta = manager.swap(key, SwapParams(zeroForOne, -int256(most), target), "");
        }
        _square(key.currency0, int128(delta >> 128));
        _square(key.currency1, int128(delta));
        return "";
    }

    function _held(address token) private view returns (uint256) {
        return IERC20(token).balanceOf(address(this));
    }

    /// @dev Pay what is owed, collect what is due.
    function _square(address token, int128 delta) private {
        if (delta > 0) {
            manager.take(token, address(this), uint128(delta));
        } else if (delta < 0) {
            uint256 owed = uint256(-int256(delta));
            manager.sync(token);
            uint256 held = _held(token);
            if (held < owed && listings[token].ours) TestToken(token).mint(address(this), owed - held);
            IERC20(token).safeTransfer(address(manager), owed);
            manager.settle();
        }
    }
}
