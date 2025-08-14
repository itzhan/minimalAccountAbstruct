// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IAccount} from "../../lib/account-abstraction/contracts/interfaces/IAccount.sol";
import {PackedUserOperation} from "lib/account-abstraction/contracts/interfaces/PackedUserOperation.sol";
import {Ownable} from "../../lib/openzeppelin-contracts/contracts/access/Ownable.sol";
import {SIG_VALIDATION_FAILED, SIG_VALIDATION_SUCCESS} from "../../lib/account-abstraction/contracts/core/Helpers.sol";
import {MessageHashUtils} from "../../lib/openzeppelin-contracts/contracts/utils/cryptography/MessageHashUtils.sol";
import {ECDSA} from "../../lib/openzeppelin-contracts/contracts/utils/cryptography/ECDSA.sol";
import {IEntryPoint} from "../../lib/account-abstraction/contracts/interfaces/IEntryPoint.sol";
import {console} from "lib/forge-std/src/console.sol";

/**
 * @title MinimalAccount
 * @author Account Abstraction Team
 * @notice A minimal ERC-4337 compliant smart contract wallet implementation
 * @dev This contract implements the IAccount interface for ERC-4337 Account Abstraction.
 *      It provides basic functionality for signature validation and transaction execution
 *      through the EntryPoint contract. The account is owned by a single EOA and supports
 *      gasless transactions via the Account Abstraction infrastructure.
 * 
 * Key Features:
 * - ERC-4337 compliant user operation validation
 * - ECDSA signature verification with EIP-191 message hashing
 * - Owner-based access control with EntryPoint exceptions
 * - Gas fee management and prefunding
 * - Direct transaction execution capabilities
 * 
 * Security Considerations:
 * - Only the owner or EntryPoint can execute transactions
 * - All user operations must be properly signed by the owner
 * - Gas fees are automatically handled during validation
 * - Reentrancy protection through access control modifiers
 */
contract MinimalAccount is IAccount, Ownable {
    /*//////////////////////////////////////////////////////////////
                             ERRORS
    //////////////////////////////////////////////////////////////*/
    
    /// @notice Thrown when a function restricted to EntryPoint is called by another address
    error MinimalAccount_NotFromEntryPoint();
    
    /// @notice Thrown when a function restricted to EntryPoint or owner is called by another address
    error MinimalAccount_NotFromEntryPointOrOwner();
    
    /// @notice Thrown when a transaction execution fails
    /// @param result The revert data from the failed call
    error MinimalAccount_CallFailed(bytes result);
    
    /// @notice Thrown when gas fee payment to EntryPoint fails during user operation validation
    error MinimalAccount__validateUserOpFaid();

    /*//////////////////////////////////////////////////////////////
                        STATE VARIABLES
    //////////////////////////////////////////////////////////////*/
    
    /// @notice The EntryPoint contract that manages user operations for this account
    /// @dev This is immutable and set during contract deployment
    IEntryPoint private immutable i_entryPoint;

    /*//////////////////////////////////////////////////////////////
                            MODIFIERS
    //////////////////////////////////////////////////////////////*/
    
    /**
     * @notice Restricts function access to only the EntryPoint contract
     * @dev Used for functions that should only be called during user operation execution
     */
    modifier requireFromEntryPoint() {
        if (msg.sender != address(i_entryPoint)) {
            revert MinimalAccount_NotFromEntryPoint();
        }
        _;
    }

    /**
     * @notice Restricts function access to only the EntryPoint contract or the account owner
     * @dev Used for functions that can be called either during user operation execution
     *      or directly by the account owner
     */
    modifier requireFromEntryPointOrOwner() {
        if (msg.sender != address(i_entryPoint) && msg.sender != owner()) {
            revert MinimalAccount_NotFromEntryPointOrOwner();
        }
        _;
    }

    /*//////////////////////////////////////////////////////////////
                           CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/
    
    /**
     * @notice Initializes the MinimalAccount with an EntryPoint address
     * @param entryPointAddress The address of the ERC-4337 EntryPoint contract
     * @dev Sets the deployer as the initial owner and stores the EntryPoint address
     */
    constructor(address entryPointAddress) Ownable(msg.sender) {
        console.log("current contract receive address is: ", msg.sender);
        console.log("current contract address is: ", address(this));
        i_entryPoint = IEntryPoint(entryPointAddress);
    }

    /**
     * @notice Allows the contract to receive ETH
     * @dev Required for gas fee payments and general ETH transfers
     */
    receive() external payable {}

    /*//////////////////////////////////////////////////////////////
                        EXTERNAL FUNCTIONS
    //////////////////////////////////////////////////////////////*/
    
    /**
     * @notice Validates a user operation according to ERC-4337 standards
     * @param userOp The packed user operation to validate
     * @param userOpHash The hash of the user operation (used for signature verification)
     * @param missingAccountFunds The amount of ETH this account needs to pay to the EntryPoint
     * @return validationData 0 for valid signature, 1 for invalid signature, or packed time range
     * @dev This function is called by the EntryPoint during user operation validation phase.
     *      It verifies the signature and handles gas fee payment to the EntryPoint.
     */
    function validateUserOp(
        PackedUserOperation calldata userOp,
        bytes32 userOpHash,
        uint256 missingAccountFunds
    ) external override requireFromEntryPoint returns (uint256 validationData) {
        validationData = validateSignature(userOpHash, userOp);
        if (validationData != SIG_VALIDATION_SUCCESS) {
            return validationData;
        }

        // Pay the EntryPoint the required gas fees
        if (missingAccountFunds > 0) {
            (bool success,) = payable(msg.sender).call{value: missingAccountFunds, gas: type(uint256).max}("");
            if (!success){
                revert MinimalAccount__validateUserOpFaid();
            }
        }

        return validationData;
    }

    /**
     * @notice Executes a transaction from this account
     * @param dst The destination address for the transaction
     * @param value The amount of ETH to send with the transaction
     * @param functionData The calldata for the transaction
     * @dev Can be called by the account owner directly or by the EntryPoint during user operation execution.
     *      This is the primary way to interact with other contracts from this account.
     */
    function execute(address dst, uint256 value, bytes calldata functionData) external requireFromEntryPointOrOwner {
        (bool success, bytes memory result) = dst.call{value: value}(functionData);
        if (!success) {
            revert MinimalAccount_CallFailed(result);
        }
    }

    /*//////////////////////////////////////////////////////////////
                         INTERNAL FUNCTIONS
    //////////////////////////////////////////////////////////////*/
    
    /**
     * @notice Validates the signature of a user operation
     * @param userOpHash The hash of the user operation to validate
     * @param userOp The packed user operation containing the signature
     * @return validationData 0 for success, 1 for failure
     * @dev Uses EIP-191 message hashing to prevent signature reuse across different contexts.
     *      The signature is verified using ECDSA recovery against the account owner's address.
     */
    function validateSignature(bytes32 userOpHash, PackedUserOperation calldata userOp)
        internal
        view
        returns (uint256)
    {
        // Apply EIP-191 message hashing to prevent signature misuse
        // Creates: keccak256("\\x19Ethereum Signed Message:\\n32" + userOpHash)
        bytes32 ethSignedMessageHash = MessageHashUtils.toEthSignedMessageHash(userOpHash);
        
        // Recover the signer address from the signature
        // If the signature is invalid, this returns address(0)
        address signer = ECDSA.recover(ethSignedMessageHash, userOp.signature);

        // Validate that the signer is the account owner
        if (signer == address(0) || signer != owner()) {
            return SIG_VALIDATION_FAILED;
        }
        return SIG_VALIDATION_SUCCESS;
    }

    /*//////////////////////////////////////////////////////////////
                             GETTERS
    //////////////////////////////////////////////////////////////*/
    
    /**
     * @notice Returns the EntryPoint contract address
     * @return The address of the EntryPoint contract used by this account
     * @dev This is useful for off-chain tools and other contracts that need to know
     *      which EntryPoint this account is compatible with
     */
    function getEntryPoint() external view returns (address) {
        return address(i_entryPoint);
    }
}
