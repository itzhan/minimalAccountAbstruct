// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "../lib/forge-std/src/Test.sol";
import {DeployMinimal} from "../script/DeployMinimal.s.sol";
import {MinimalAccount} from "../src/ethereum/MinimalAccount.sol";
import {HelpConfig} from "../script/HelpConfig.s.sol";
import {ERC20Mock} from "../lib/openzeppelin-contracts/contracts/mocks/token/ERC20Mock.sol";
import {SendPackedUserOp} from "../script/SendPackedUserOp.s.sol";
import {PackedUserOperation} from "lib/account-abstraction/contracts/interfaces/PackedUserOperation.sol";
import {IEntryPoint} from "lib/account-abstraction/contracts/interfaces/IEntryPoint.sol";
import {ECDSA} from "lib/openzeppelin-contracts/contracts/utils/cryptography/ECDSA.sol";
import {MessageHashUtils} from "lib/openzeppelin-contracts/contracts/utils/cryptography/MessageHashUtils.sol";

contract MinimalAccountTest is Test {
    SendPackedUserOp sendPackedUserOpScript;
    uint256 constant AMOUNT = 100;
    DeployMinimal deployer;
    HelpConfig.NetworkConfig networkConfig;
    MinimalAccount minimalAccount;

    ERC20Mock usdc;
    address randomUser;

    function setUp() external {
        deployer = new DeployMinimal();
        (minimalAccount, networkConfig) = deployer.run();
        sendPackedUserOpScript = new SendPackedUserOp();

        usdc = new ERC20Mock();
        randomUser = makeAddr("randomUser");
    }

    function testOwnerExecuteCommands() external {
        assertEq(usdc.balanceOf(address(minimalAccount)), 0);
        bytes memory functionData = abi.encodeWithSelector(ERC20Mock.mint.selector, address(minimalAccount), AMOUNT);

        vm.prank(minimalAccount.owner());
        minimalAccount.execute(address(usdc), 0, functionData);

        assertEq(usdc.balanceOf(address(minimalAccount)), AMOUNT, "MinimalAccount should have minted USDC");
    }

    function testNonOwnerExecuteCommands() external {
        assertEq(usdc.balanceOf(address(minimalAccount)), 0);
        bytes memory functionData = abi.encodeWithSelector(usdc.mint.selector, address(minimalAccount), AMOUNT);

        vm.prank(randomUser);
        vm.expectRevert(MinimalAccount.MinimalAccount_NotFromEntryPointOrOwner.selector);
        minimalAccount.execute(address(usdc), 0, functionData);
    }

    function testRecoverSignedOp() external view {
        // 构造用户的操作数据
        bytes memory functionData = abi.encodeWithSelector(usdc.mint.selector, address(minimalAccount), 100);
        bytes memory executeCallData =
            abi.encodeWithSelector(minimalAccount.execute.selector, address(usdc), 0, functionData);
        // 签名
        PackedUserOperation memory userOp =
            sendPackedUserOpScript.generateSignedUserOperation(executeCallData, address(minimalAccount), networkConfig);

        // 解密：获取 op 的 hash，并进行 recover
        bytes32 userOpHash = IEntryPoint(networkConfig.entryPoint).getUserOpHash(userOp);
        bytes32 ethSignedMessageHash = MessageHashUtils.toEthSignedMessageHash(userOpHash);
        address actualSigner = ECDSA.recover(ethSignedMessageHash, userOp.signature);
        assertEq(actualSigner, minimalAccount.owner(), "Signer recovery failed");
    }

    function testValidateUserOp() external {
        assertEq(usdc.balanceOf(address(minimalAccount)), 0);

        // 处理用户的操作数据，并签名
        address dest = address(usdc);
        uint256 value = 0;
        bytes memory functionData = abi.encodeWithSelector(usdc.mint.selector, address(minimalAccount), AMOUNT);
        bytes memory executeCallData =
            abi.encodeWithSelector(MinimalAccount.execute.selector, dest, value, functionData);
        PackedUserOperation memory packedUserOp =
            sendPackedUserOpScript.generateSignedUserOperation(executeCallData, address(minimalAccount), networkConfig);

        // 解密用户操作哈希数据，并进行验证
        bytes32 userOperationHash = IEntryPoint(networkConfig.entryPoint).getUserOpHash(packedUserOp);
        uint256 missingAccountFunds = 1 ether;
        // ensure account has enough ETH to cover prefund deposit during validateUserOp
        vm.deal(address(minimalAccount), missingAccountFunds);
        vm.prank(networkConfig.entryPoint);
        uint256 validationData = minimalAccount.validateUserOp(packedUserOp, userOperationHash, missingAccountFunds);

        assertEq(validationData, 0);
    }

    function testEntryPointCanExecuteCommands() external {
        assertEq(usdc.balanceOf(address(minimalAccount)), 0);

        // 处理用户的操作数据，并签名
        address dest = address(usdc);
        uint256 value = 0;
        bytes memory functionData = abi.encodeWithSelector(usdc.mint.selector, address(minimalAccount), AMOUNT);
        bytes memory executeCallData =
            abi.encodeWithSelector(MinimalAccount.execute.selector, dest, value, functionData);
        PackedUserOperation memory packedUserOp =
            sendPackedUserOpScript.generateSignedUserOperation(executeCallData, address(minimalAccount), networkConfig);

        vm.deal(address(minimalAccount), 1 ether); // Deals 1 ETH to minimalAccount

        PackedUserOperation[] memory ops = new PackedUserOperation[](1);
        ops[0] = packedUserOp;
        vm.prank(randomUser); // 模拟 Bundlers
        IEntryPoint(networkConfig.entryPoint).handleOps(ops, payable(randomUser));

        assertEq(usdc.balanceOf(address(minimalAccount)), AMOUNT);
    }
}
