// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IERC20} from "openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "openzeppelin-contracts/contracts/access/Ownable.sol";
import {Address} from "openzeppelin-contracts/contracts/utils/Address.sol";

interface IWeth is IERC20 {
    function deposit() external payable;
    function withdraw(uint256) external;
}

/**
 * @title  Test bridge pool
 * @notice Testnets only. Stands in for Across's SpokePool between Sepolia and Base Sepolia: `deposit`
 *         and its event are Across's, so AcrossBridgeProtocol and the apps use it as they do the real
 *         one. One pool stands on each chain; Bitty's server reads the deposits of one and pays them
 *         out of the other with {fill}.
 * @dev    Trusted, unlike Across: the owner is the only one who fills, and can take the money out. Only
 *         a route the owner set is accepted and never for more out than in, so every deposit can be paid.
 */
contract TestBridgePool is Ownable {
    using SafeERC20 for IERC20;

    struct Deposit {
        address depositor;
        address recipient;
        address inputToken;
        address outputToken;
        uint256 inputAmount;
        uint256 outputAmount;
        uint256 destinationChainId;
        uint64 blockNumber;
        uint64 timestamp;
    }

    struct Fill {
        uint64 blockNumber;
        uint64 timestamp;
    }

    /// Across's event.
    event FundsDeposited(
        bytes32 inputToken,
        bytes32 outputToken,
        uint256 inputAmount,
        uint256 outputAmount,
        uint256 indexed destinationChainId,
        uint256 indexed depositId,
        uint32 quoteTimestamp,
        uint32 fillDeadline,
        uint32 exclusivityDeadline,
        bytes32 indexed depositor,
        bytes32 recipient,
        bytes32 exclusiveRelayer,
        bytes message
    );
    event Filled(
        uint256 indexed originChainId, uint256 indexed depositId, address indexed recipient, address token, uint256 amount
    );
    event RouteSet(address indexed inputToken, uint256 indexed destinationChainId, address outputToken);

    error NoRoute();
    error BadAmount();
    error BadRecipient();
    error MessageNotSupported();
    error AlreadyFilled();

    address public immutable wrappedNativeToken;
    /// input token here => destination chain => what arrives there; both of the same decimals.
    mapping(address => mapping(uint256 => address)) public routes;
    /// origin chain => its deposit id => when it was paid here.
    mapping(uint256 => mapping(uint256 => Fill)) public fills;
    Deposit[] private _deposits;

    constructor(address weth, address owner_) Ownable(owner_) {
        wrappedNativeToken = weth;
    }

    receive() external payable {}

    function setRoute(address inputToken, uint256 destinationChainId, address outputToken) external onlyOwner {
        routes[inputToken][destinationChainId] = outputToken;
        emit RouteSet(inputToken, destinationChainId, outputToken);
    }

    function depositCount() external view returns (uint256) {
        return _deposits.length;
    }

    function depositAt(uint256 id) external view returns (Deposit memory) {
        return _deposits[id];
    }

    function deposit(
        bytes32 depositor,
        bytes32 recipient,
        bytes32 inputToken,
        bytes32 outputToken,
        uint256 inputAmount,
        uint256 outputAmount,
        uint256 destinationChainId,
        bytes32 exclusiveRelayer,
        uint32 quoteTimestamp,
        uint32 fillDeadline,
        uint32 exclusivityParameter,
        bytes calldata message
    ) external payable {
        address input = _address(inputToken);
        address output = _address(outputToken);
        address to = _address(recipient);
        if (output == address(0) || routes[input][destinationChainId] != output) revert NoRoute();
        if (to == address(0)) revert BadRecipient();
        if (outputAmount == 0 || outputAmount > inputAmount) revert BadAmount();
        if (message.length != 0) revert MessageNotSupported();

        if (msg.value != 0) {
            if (input != wrappedNativeToken || msg.value != inputAmount) revert BadAmount();
            IWeth(wrappedNativeToken).deposit{value: msg.value}();
        } else {
            IERC20(input).safeTransferFrom(msg.sender, address(this), inputAmount);
        }
        uint256 id = _deposits.length;
        _deposits.push(
            Deposit({
                depositor: _address(depositor),
                recipient: to,
                inputToken: input,
                outputToken: output,
                inputAmount: inputAmount,
                outputAmount: outputAmount,
                destinationChainId: destinationChainId,
                blockNumber: uint64(block.number),
                timestamp: uint64(block.timestamp)
            })
        );
        emit FundsDeposited(
            inputToken,
            outputToken,
            inputAmount,
            outputAmount,
            destinationChainId,
            id,
            quoteTimestamp,
            fillDeadline,
            exclusivityParameter,
            depositor,
            recipient,
            exclusiveRelayer,
            message
        );
    }

    /// Pays the other chain's deposit `depositId`, once. ETH arrives as Across delivers it: wrapped to
    /// a contract, as the coin itself to an account.
    function fill(uint256 originChainId, uint256 depositId, address token, address recipient, uint256 amount)
        external
        onlyOwner
    {
        Fill storage f = fills[originChainId][depositId];
        if (f.blockNumber != 0) revert AlreadyFilled();
        f.blockNumber = uint64(block.number);
        f.timestamp = uint64(block.timestamp);
        if (token == wrappedNativeToken && recipient.code.length == 0) {
            IWeth(token).withdraw(amount);
            Address.sendValue(payable(recipient), amount);
        } else {
            IERC20(token).safeTransfer(recipient, amount);
        }
        emit Filled(originChainId, depositId, recipient, token, amount);
    }

    function withdraw(address token, address to, uint256 amount) external onlyOwner {
        if (token == address(0)) Address.sendValue(payable(to), amount);
        else IERC20(token).safeTransfer(to, amount);
    }

    function _address(bytes32 b) private pure returns (address) {
        if (uint256(b) >> 160 != 0) revert BadRecipient();
        return address(uint160(uint256(b)));
    }
}
