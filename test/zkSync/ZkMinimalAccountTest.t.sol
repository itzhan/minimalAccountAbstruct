// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {ZkMinimalAccount} from "src/zksync/ZkMinimalAccount.sol"; // Contract to be tested
import {ERC20Mock} from "@openzeppelin/contracts/mocks/token/ERC20Mock.sol"; // For test interactions
import {Transaction} from
    "lib/foundry-era-contracts/src/system-contracts/contracts/libraries/MemoryTransactionHelper.sol";
import {MemoryTransactionHelper} from
    "lib/foundry-era-contracts/src/system-contracts/contracts/libraries/MemoryTransactionHelper.sol";
import {MessageHashUtils} from
    "lib/foundry-era-contracts/lib/openzeppelin-contracts/contracts/utils/cryptography/MessageHashUtils.sol";
import {BOOTLOADER_FORMAL_ADDRESS} from "lib/foundry-era-contracts/src/system-contracts/contracts/Constants.sol";
import {IAccount} from "lib/foundry-era-contracts/src/system-contracts/contracts/interfaces/IAccount.sol";
import {console} from "forge-std/console.sol";
import {ECDSA} from "lib/foundry-era-contracts/lib/openzeppelin-contracts/contracts/utils/cryptography/ECDSA.sol";

contract ZkMinimalAccountTest is Test {
    using MessageHashUtils for Transaction;

    bytes4 constant ACCOUNT_VALIDATION_SUCCESS_MAGIC = IAccount.validateTransaction.selector;
    uint256 constant AMOUNT = 1 ether; // A standard amount for minting/transfers
    bytes32 constant EMPTY_BYTES32 = bytes32(0);
    address ANVIL_DEFAULT_ACCOUNT = 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266;
    uint256 ANVIL_DEFAULT_KEY = 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;

    ZkMinimalAccount minimalAccount;
    ERC20Mock usdc;

    function setUp() public {
        minimalAccount = new ZkMinimalAccount();
        minimalAccount.transferOwnership(ANVIL_DEFAULT_ACCOUNT);
        vm.deal(address(minimalAccount), 1 ether);
        usdc = new ERC20Mock(); // Deploy a mock ERC20 token
    }

    function testZkOwnerCanExecuteCommands() external {
        // Arrange
        bytes memory functionData = abi.encodeWithSignature("mint(address,uint256)", address(minimalAccount), AMOUNT);
        address to = address(usdc);
        uint256 value = 0; // No Eth transfer for this call

        Transaction memory transaction = _createUnsignedTransaction(
            minimalAccount.owner(), // 'from' is the owner of the smart account
            113, // Transaction type for zkSync AA (0x71)
            to, // 'to' is the USDC contract address
            value, // 'value' is 0 for this mint call
            functionData // 'data' is the encoded mint function call
        );

        // Act
        vm.prank(minimalAccount.owner());
        minimalAccount.executeTransaction(EMPTY_BYTES32, EMPTY_BYTES32, transaction);

        // Assert
        assertEq(usdc.balanceOf(address(minimalAccount)), AMOUNT, "USDC balance should increase");
    }

    function testValidateTransaction() external {
        // Arrange  用户进行签名,然后验证
        bytes memory functionData = abi.encodeWithSignature("mint(address,uint256)", address(minimalAccount), AMOUNT);
        address to = address(usdc);
        uint256 value = 0; 

        Transaction memory unSignedTransaction = _createUnsignedTransaction(
            minimalAccount.owner(), // from is minimalAccount owner
            113,    
            to,
            value,
            functionData
        );
        Transaction memory signTransaction = _signTransaction(unSignedTransaction);

        // Act
        vm.prank(BOOTLOADER_FORMAL_ADDRESS);
        bytes4 magic = minimalAccount.validateTransaction(EMPTY_BYTES32, EMPTY_BYTES32, signTransaction);

        // Assert
        assertEq(magic, ACCOUNT_VALIDATION_SUCCESS_MAGIC, "Validation did not return success magic");
    }

    /*//////////////////////////////////////////////////////////////
                            HELPER FUNCTION
    //////////////////////////////////////////////////////////////*/
    function _createUnsignedTransaction(address _from, uint256 txType, address _to, uint256 value, bytes memory data)
        internal
        view
        returns (Transaction memory)
    {
        bytes32[] memory factoryDeps = new bytes32[](0);
        uint256 nonce = vm.getNonce(address(minimalAccount));

        return Transaction({
            txType: txType,
            from: uint256(uint160(_from)),
            to: uint256(uint160(_to)),
            gasLimit: 100000,
            gasPerPubdataByteLimit: 800,
            maxFeePerGas: 1000000000, // 1 gwei
            maxPriorityFeePerGas: 1000000000, // 1 gwei
            paymaster: uint256(0),
            nonce: nonce,
            value: value,
            reserved: [uint256(0), uint256(0), uint256(0), uint256(0)],
            data: data,
            signature: "",
            factoryDeps: factoryDeps,
            paymasterInput: "",
            reservedDynamic: ""
        });
    }

    function _signTransaction(Transaction memory _transaction) internal view returns (Transaction memory) {
        bytes32 unsignedTransactionHash = MemoryTransactionHelper.encodeHash(_transaction);

        uint8 v;
        bytes32 r;
        bytes32 s;
        (v, r, s) = vm.sign(ANVIL_DEFAULT_KEY, unsignedTransactionHash);

        Transaction memory signedTransaction = _transaction;
        signedTransaction.signature = abi.encodePacked(r, s, v);

        return signedTransaction;
    }
}
