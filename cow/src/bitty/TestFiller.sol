// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

struct PoolKey {
    address currency0;
    address currency1;
    uint24 fee;
    int24 tickSpacing;
    address hooks;
}

struct SwapParams {
    bool zeroForOne;
    int256 amountSpecified;
    uint160 sqrtPriceLimitX96;
}

/// @dev What is used of Uniswap v4's PoolManager.
interface IPoolManager {
    function unlock(bytes calldata data) external returns (bytes memory);
    function swap(PoolKey memory key, SwapParams memory p, bytes calldata hookData) external returns (int256 delta);
    function sync(address currency) external;
    function settle() external payable returns (uint256);
    function take(address currency, address to, uint256 amount) external;
}

interface ITestMarket {
    function manager() external view returns (address);
    function dollar() external view returns (address);
}

interface IERC20 {
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}

/**
 * @title  Bitty test filler
 * @notice Swaps over Bitty's testnet pools, which are all against our test USDC, for the settlement of a
 *         CoW order: from the caller, to the caller. Holds nothing and has no owner.
 * @dev    At the same address on every testnet: it asks the test market, which is too, what differs.
 */
contract TestFiller {
    uint160 private constant MIN_SQRT = 4295128739 + 1;
    uint160 private constant MAX_SQRT = 1461446703485210103287273052203988822378723970342 - 1;

    IPoolManager public immutable manager;
    address public immutable dollar;

    error NotManager();
    error TooLittleLiquidity();
    error OverLimit(uint256 amount);
    error Quoted(uint256 amount);

    constructor(address market) {
        manager = IPoolManager(ITestMarket(market).manager());
        dollar = ITestMarket(market).dollar();
    }

    /// @notice Sell exactly `amount` for at least `limit`; returns what was bought.
    function swapIn(address sell, address buy, uint256 amount, uint256 limit) external returns (uint256) {
        return _run(sell, buy, amount, limit, false);
    }

    /// @notice Buy exactly `amount` for at most `limit`; returns what was sold.
    function swapOut(address sell, address buy, uint256 amount, uint256 limit) external returns (uint256) {
        return _run(sell, buy, amount, limit, true);
    }

    function _run(address sell, address buy, uint256 amount, uint256 limit, bool out) private returns (uint256) {
        return abi.decode(manager.unlock(abi.encode(msg.sender, sell, buy, amount, limit, out)), (uint256));
    }

    /// @notice What {swapIn} would buy, or {swapOut} (`out`) would sell. To be called, not sent.
    function quote(address sell, address buy, uint256 amount, bool out) external returns (uint256) {
        try manager.unlock(abi.encode(address(0), sell, buy, amount, uint256(0), out)) {
            revert();
        } catch (bytes memory why) {
            if (why.length != 36 || bytes4(why) != Quoted.selector) revert TooLittleLiquidity();
            assembly ("memory-safe") {
                mstore(0, mload(add(why, 36)))
                return(0, 32)
            }
        }
    }

    function unlockCallback(bytes calldata data) external returns (bytes memory) {
        if (msg.sender != address(manager)) revert NotManager();
        (address who, address sell, address buy, uint256 amount, uint256 limit, bool out) =
            abi.decode(data, (address, address, address, uint256, uint256, bool));
        bool direct = sell == dollar || buy == dollar;
        // Bought exactly, the second pool goes first: it says how many dollars the first has to give.
        uint256 other = direct
            ? _hop(sell, buy, amount, out)
            : out
                ? _hop(sell, dollar, _hop(dollar, buy, amount, true), true)
                : _hop(dollar, buy, _hop(sell, dollar, amount, false), false);
        if (who == address(0)) revert Quoted(other);
        if (out ? other > limit : other < limit) revert OverLimit(other);
        manager.sync(sell);
        IERC20(sell).transferFrom(who, address(manager), out ? other : amount);
        manager.settle();
        manager.take(buy, who, out ? amount : other);
        return abi.encode(other);
    }

    /// @dev One pool: the amount of the other side.
    function _hop(address sell, address buy, uint256 amount, bool out) private returns (uint256) {
        bool zeroForOne = sell < buy;
        PoolKey memory key = zeroForOne ? PoolKey(sell, buy, 100, 1, address(0)) : PoolKey(buy, sell, 100, 1, address(0));
        int256 delta = manager.swap(
            key, SwapParams(zeroForOne, out ? int256(amount) : -int256(amount), zeroForOne ? MIN_SQRT : MAX_SQRT), ""
        );
        (int256 sold, int256 bought) = zeroForOne
            ? (int256(int128(delta >> 128)), int256(int128(delta)))
            : (int256(int128(delta)), int256(int128(delta >> 128)));
        // A pool that ran out stops early.
        if (sold >= 0 || bought <= 0 || (out ? uint256(bought) : uint256(-sold)) != amount) revert TooLittleLiquidity();
        return out ? uint256(-sold) : uint256(bought);
    }
}
