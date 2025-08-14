// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "../lib/forge-std/src/Script.sol";
import {HelpConfig} from "./HelpConfig.s.sol";
import {MinimalAccount} from "../src/ethereum/MinimalAccount.sol";

/**
 * @title DeployMinimal
 * @author Account Abstraction Team
 * @notice Deployment script for MinimalAccount contracts
 * @dev This script handles the deployment of MinimalAccount contracts across different networks.
 *      It uses HelpConfig to manage network-specific configurations and ensures proper
 *      deployment with the correct EntryPoint addresses.
 * 
 * Usage:
 * - Local: forge script script/DeployMinimal.s.sol --rpc-url http://localhost:8545 --broadcast
 * - Testnet: forge script script/DeployMinimal.s.sol --rpc-url $SEPOLIA_RPC_URL --broadcast --verify
 * - Mainnet: forge script script/DeployMinimal.s.sol --rpc-url $ARBITRUM_RPC_URL --broadcast --verify
 */
contract DeployMinimal is Script {
    /**
     * @notice Main deployment function
     * @return minimalAccount The deployed MinimalAccount contract
     * @return config The network configuration used for deployment
     * @dev Deploys a new MinimalAccount contract using the appropriate network configuration.
     *      The deployment account and EntryPoint address are determined by the current network.
     */
    function run() external returns (MinimalAccount, HelpConfig.NetworkConfig memory) {
        HelpConfig helpConfig = new HelpConfig();
        HelpConfig.NetworkConfig memory config = helpConfig.getArbMainnetConfig();

        vm.startBroadcast(config.account);
        MinimalAccount minimalAccount = new MinimalAccount(config.entryPoint);
        vm.stopBroadcast();

        return (minimalAccount, config);
    }
}
