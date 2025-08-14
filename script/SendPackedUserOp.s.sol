// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "lib/forge-std/src/Script.sol";
import {PackedUserOperation} from "lib/account-abstraction/contracts/interfaces/PackedUserOperation.sol";
import {IEntryPoint} from "../lib/account-abstraction/contracts/interfaces/IEntryPoint.sol";
import {HelpConfig} from "./HelpConfig.s.sol";
import {MessageHashUtils} from "../lib/openzeppelin-contracts/contracts/utils/cryptography/MessageHashUtils.sol";

contract SendPackedUserOp is Script {
    using MessageHashUtils for bytes32;

    function run() external {}

    function generateSignedUserOperation(
        bytes memory callData,
        address minimalAccount,
        HelpConfig.NetworkConfig memory config
    ) external view returns (PackedUserOperation memory) {
        // 构造 unSignedUserOp
        uint256 nonce = IEntryPoint(config.entryPoint).getNonce(minimalAccount, 0);
        PackedUserOperation memory userOp = _generateUnSignedUserOperation(nonce, callData, minimalAccount);

        uint256 privateKey = vm.envUint("FOUNDRY_DEFAULT_WALLET");

        // 获取 opHash，加上 eth 前缀信息，使用私钥对其进行签名
        bytes32 userOpHash = IEntryPoint(config.entryPoint).getUserOpHash(userOp);
        bytes32 digest = userOpHash.toEthSignedMessageHash();
        uint8 v;
        bytes32 r;
        bytes32 s;
        if (block.chainid == 31337) {
            (v, r, s) = vm.sign(privateKey, digest);
        } else {
            (v, r, s) = vm.sign(config.account, digest);
        }

        bytes memory signature = abi.encodePacked(r, s, v);
        userOp.signature = signature;

        return userOp;
    }

    /*//////////////////////////////////////////////////////////////
                            HELPER_FUNCTION
    //////////////////////////////////////////////////////////////*/
    function _generateUnSignedUserOperation(uint256 nonce, bytes memory callData, address sender)
        internal
        pure
        returns (PackedUserOperation memory)
    {
        // gas定义
        uint128 verificationGasLimit = 16777216;
        uint128 callGasLimit = verificationGasLimit; // Often different in practice
        uint128 maxPriorityFeePerGas = 256;
        uint128 maxFeePerGas = maxPriorityFeePerGas; // Simplification for example

        // Pack accountGasLimits: (verificationGasLimit << 128) | callGasLimit
        bytes32 accountGasLimits = bytes32((uint256(verificationGasLimit) << 128) | uint256(callGasLimit));

        // Pack gasFees: (maxFeePerGas << 128) | maxPriorityFeePerGas
        bytes32 gasFees = bytes32((uint256(maxFeePerGas) << 128) | uint256(maxPriorityFeePerGas));

        return PackedUserOperation({
            sender: sender,
            nonce: nonce,
            initCode: "", // Empty for existing accounts
            callData: callData,
            accountGasLimits: accountGasLimits,
            preVerificationGas: verificationGasLimit, // Often related to verificationGasLimit
            gasFees: gasFees,
            paymasterAndData: "", // Empty if not using a paymaster
            signature: "" // Crucially, the signature is blank for an unsigned operation
        });
    }
}
