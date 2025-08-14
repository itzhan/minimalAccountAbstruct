// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IAccount} from "lib/foundry-era-contracts/src/system-contracts/contracts/interfaces/IAccount.sol";
import {SystemContractsCaller} from
    "lib/foundry-era-contracts/src/system-contracts/contracts/libraries/SystemContractsCaller.sol";
import {
    NONCE_HOLDER_SYSTEM_CONTRACT,
    BOOTLOADER_FORMAL_ADDRESS,
    DEPLOYER_SYSTEM_CONTRACT
} from "lib/foundry-era-contracts/src/system-contracts/contracts/Constants.sol";
import {INonceHolder} from "lib/foundry-era-contracts/src/system-contracts/contracts/interfaces/INonceHolder.sol";
import {
    MemoryTransactionHelper,
    Transaction
} from "lib/foundry-era-contracts/src/system-contracts/contracts/libraries/MemoryTransactionHelper.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Utils} from "lib/foundry-era-contracts/src/system-contracts/contracts/libraries/Utils.sol";

/**
 * @title ZkMinimalAccount
 * @author Account Abstraction Team
 * @notice A minimal account abstraction implementation for zkSync Era
 * @dev This contract implements the IAccount interface for zkSync's native account abstraction.
 *      Unlike Ethereum's ERC-4337, zkSync has built-in account abstraction support through
 *      the bootloader and system contracts. This implementation provides basic functionality
 *      for signature validation and transaction execution within zkSync's architecture.
 * 
 * Key Features:
 * - Native zkSync account abstraction compliance
 * - ECDSA signature verification for transaction validation
 * - Bootloader integration for transaction processing
 * - System contract interaction for nonce management
 * - Owner-based access control with bootloader exceptions
 * - Support for contract deployment through system contracts
 * 
 * zkSync Specific Features:
 * - Nonce management through NONCE_HOLDER_SYSTEM_CONTRACT
 * - Transaction fee payment through bootloader
 * - Support for paymaster integration (placeholder implementation)
 * - Direct transaction execution from external callers
 * 
 * Security Considerations:
 * - Only the owner or bootloader can execute transactions
 * - All transactions must be properly signed by the owner
 * - Nonce validation prevents replay attacks
 * - Balance validation ensures sufficient funds for transaction fees
 */
contract ZkMinimalAccount is IAccount, Ownable {
    using MemoryTransactionHelper for Transaction;

    /// @notice Magic value returned by validateTransaction for successful validation
    bytes4 constant ACCOUNT_VALIDATION_SUCCESS_MAGIC = IAccount.validateTransaction.selector;

    /*//////////////////////////////////////////////////////////////
                                 ERRORS
    //////////////////////////////////////////////////////////////*/
    
    /// @notice Thrown when the account doesn't have enough balance to cover transaction costs
    error ZkMinimalAccount__NotEnoughBalance();
    
    /// @notice Thrown when a function restricted to bootloader is called by another address
    error ZkMinimalAccount__NotFromBootloader();
    
    /// @notice Thrown when a function restricted to bootloader or owner is called by another address
    error ZkMinimalAccount__NotFromBootloaderOrOwner();
    
    /// @notice Thrown when transaction execution fails
    error ZkMinimalAccount__ExecutionFail();
    
    /// @notice Thrown when payment to bootloader fails
    error ZkMinimalAccount__FailedToPay();
    
    /// @notice Thrown when signature validation fails
    error ZkMinimalAccount__invalidSignature();

    /*//////////////////////////////////////////////////////////////
                                MODIFIERS
    //////////////////////////////////////////////////////////////*/
    
    /**
     * @notice Restricts function access to only the zkSync bootloader
     * @dev Used for functions that should only be called during transaction processing by the bootloader
     */
    modifier requireFromBootloader() {
        if (msg.sender != BOOTLOADER_FORMAL_ADDRESS) {
            revert ZkMinimalAccount__NotFromBootloader();
        }
        _;
    }

    /**
     * @notice Restricts function access to only the bootloader or the account owner
     * @dev Used for functions that can be called either during transaction processing
     *      or directly by the account owner
     */
    modifier requireFromBootloaderOrOwner() {
        if (msg.sender != BOOTLOADER_FORMAL_ADDRESS && msg.sender != owner()) {
            revert ZkMinimalAccount__NotFromBootloaderOrOwner();
        }
        _;
    }

    /*//////////////////////////////////////////////////////////////
                                CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/
    
    /**
     * @notice Initializes the ZkMinimalAccount
     * @dev Sets the deployer as the initial owner. No EntryPoint needed for zkSync.
     */
    constructor() Ownable(msg.sender) {}
    
    /**
     * @notice Allows the contract to receive ETH
     * @dev Required for transaction fee payments and general ETH transfers
     */
    receive() external payable {}

    /*//////////////////////////////////////////////////////////////
                           EXTERNAL FUNCTIONS
    //////////////////////////////////////////////////////////////*/
    
    /**
     * @notice Validates a transaction according to zkSync account abstraction standards
     * @param _txHash The hash of the transaction (unused in this implementation)
     * @param _suggestedSignedHash The suggested signed hash (unused in this implementation)
     * @param _transaction The transaction to validate
     * @return magic The magic value indicating successful validation
     * @dev Called by the bootloader during transaction validation phase.
     *      Validates signature, nonce, and account balance.
     */
    function validateTransaction(
        bytes32, /*_txHash*/
        bytes32, /*_suggestedSignedHash*/
        Transaction calldata _transaction
    ) external payable override requireFromBootloader returns (bytes4 magic) {
        return _validateTransaction(_transaction);
    }

    /**
     * @notice Executes a validated transaction
     * @param _txHash The hash of the transaction (unused in this implementation)
     * @param _suggestedSignedHash The suggested signed hash (unused in this implementation)
     * @param _transaction The transaction to execute
     * @dev Called by the bootloader during transaction execution phase.
     *      Can also be called directly by the account owner.
     */
    function executeTransaction(
        bytes32, /*_txHash*/
        bytes32, /*_suggestedSignedHash*/
        Transaction calldata _transaction
    ) external payable override requireFromBootloaderOrOwner {
        return _executeTransaction(_transaction);
    }

    /**
     * @notice Pays the bootloader for transaction processing
     * @param _txHash The hash of the transaction (unused in this implementation)
     * @param _suggestedSignedHash The suggested signed hash (unused in this implementation)
     * @param _transaction The transaction being paid for
     * @dev Transfers the required fee amount to the bootloader
     */
    function payForTransaction(bytes32, /*_txHash*/ bytes32, /*_suggestedSignedHash*/ Transaction calldata _transaction)
        external
        payable
        override
    {
        bool success = MemoryTransactionHelper.payToTheBootloader(_transaction);
        if (!success) {
            revert ZkMinimalAccount__FailedToPay();
        }
    }

    /**
     * @notice Allows external parties to execute transactions on behalf of the account
     * @param _transaction The transaction to execute
     * @dev Validates the transaction signature before execution. Useful for meta-transactions
     *      and third-party transaction submission.
     */
    function executeTransactionFromOutside(Transaction calldata _transaction) external payable override {
        bytes4 magic = _validateTransaction(_transaction);
        if (magic != ACCOUNT_VALIDATION_SUCCESS_MAGIC) {
            revert ZkMinimalAccount__invalidSignature();
        }
        _executeTransaction(_transaction);
    }

    /**
     * @notice Prepares the account for paymaster-sponsored transactions
     * @param _txHash The hash of the transaction (unused in this implementation)
     * @param _suggestedSignedHash The suggested signed hash (unused in this implementation)
     * @param _transaction The transaction being sponsored (unused in this implementation)
     * @dev Currently not implemented. This would be used for paymaster integration
     *      to allow third parties to sponsor transaction fees.
     */
    function prepareForPaymaster(
        bytes32, /*_txHash*/
        bytes32, /*_suggestedSignedHash*/
        Transaction calldata /*_transaction*/
    ) external payable override {
        revert("Not implemented"); // Placeholder for future paymaster support
    }

    /*//////////////////////////////////////////////////////////////
                            INTERNAL FUNCTIONS
    //////////////////////////////////////////////////////////////*/
    
    /**
     * @notice Executes a transaction using zkSync's system contracts
     * @param _transaction The transaction to execute
     * @dev Handles both regular contract calls and system contract interactions.
     *      For deployer system contract calls, uses SystemContractsCaller for proper handling.
     *      For regular calls, uses inline assembly for gas efficiency.
     */
    function _executeTransaction(Transaction calldata _transaction) internal {
        address to = address(uint160(_transaction.to));
        uint128 value = Utils.safeCastToU128(_transaction.value);
        bytes memory data = _transaction.data;
        
        // Special handling for contract deployment through system contracts
        if (to == address(DEPLOYER_SYSTEM_CONTRACT)) {
            uint32 gas = Utils.safeCastToU32(gasleft());
            SystemContractsCaller.systemCallWithPropagatedRevert(gas, to, value, data);
        } else {
            // Regular contract call using assembly for gas efficiency
            bool success;
            assembly {
                success := call(gas(), to, value, add(data, 0x20), mload(data), 0, 0)
            }
            if (!success) {
                revert ZkMinimalAccount__ExecutionFail();
            }
        }
    }

    /**
     * @notice Validates a transaction according to zkSync account abstraction standards
     * @param _transaction The transaction to validate
     * @return magic The magic value indicating validation result
     * @dev Performs comprehensive validation including:
     *      1. Nonce management through system contracts
     *      2. Balance verification for transaction fees
     *      3. ECDSA signature verification against account owner
     */
    function _validateTransaction(Transaction calldata _transaction) internal returns (bytes4 magic) {
        // 1. Nonce Management - Increment nonce through system contract
        SystemContractsCaller.systemCallWithPropagatedRevert(
            uint32(gasleft()),
            address(NONCE_HOLDER_SYSTEM_CONTRACT),
            0,
            abi.encodeCall(INonceHolder.incrementMinNonceIfEquals, _transaction.nonce)
        );

        // 2. Balance Verification - Ensure sufficient funds for transaction costs
        uint256 requireBalance = _transaction.totalRequiredBalance();
        if (address(this).balance < requireBalance) {
            revert ZkMinimalAccount__NotEnoughBalance();
        }
        
        // 3. Signature Validation - Verify transaction is signed by account owner
        bytes32 encodeHash = _transaction.encodeHash();
        address signer = ECDSA.recover(encodeHash, _transaction.signature);
        bool isValidSigner = signer == owner();
        
        // 4. Return validation result
        if (isValidSigner) {
            magic = ACCOUNT_VALIDATION_SUCCESS_MAGIC;
        } else {
            magic = bytes4(0);
        }

        return magic;
    }
}
