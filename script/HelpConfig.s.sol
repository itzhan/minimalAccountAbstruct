// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "../lib/forge-std/src/Script.sol";
import {EntryPoint} from "lib/account-abstraction/contracts/core/EntryPoint.sol";
import {console} from "lib/forge-std/src/console.sol";

// 需要部署人的地址 以及 enterPoint地址
contract HelpConfig is Script {
    struct NetworkConfig {
        address account;
        address entryPoint;
    }

    error HelperConfig__InvalidChainId();

    // Chain Id
    uint256 constant ETH_SEPOLIA_CHAIN_ID = 11155111;
    uint256 constant ZKSYNC_SEPOLIA_CHAIN_ID = 300;
    uint256 constant LOCAL_CHAIN_ID = 31337; // Anvil default
    uint256 constant ARB_CHAIN_ID = 42161;
    // Burned account
    address constant BURNER_WALLET = 0x1a99ab4AF56B69C030550Eec2a44015d4aa57082;
    address constant FOUNDRY_DEFAULT_WALLET = 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266;

    // State variable
    NetworkConfig private localNetworkConfig;
    mapping(uint256 => NetworkConfig) private networks;

    function run() external {
        networks[ETH_SEPOLIA_CHAIN_ID] = getEthConfig();
        networks[ZKSYNC_SEPOLIA_CHAIN_ID] = getZksyncConfig();
        networks[ARB_CHAIN_ID] = getArbMainnetConfig();
    }

    function getEthConfig() internal pure returns (NetworkConfig memory) {
        return NetworkConfig({account: BURNER_WALLET, entryPoint: 0x5FF137D4b0FDCD49DcA30c7CF57E578a026d2789});
    }

    function getZksyncConfig() internal pure returns (NetworkConfig memory) {
        return NetworkConfig({account: BURNER_WALLET, entryPoint: address(0)});
    }

    // 这里需要创建 mock EntryPoint 合约
    function getOrCreateAnvilEthConfig() public returns (NetworkConfig memory) {
        if (localNetworkConfig.account != address(0)) {
            return localNetworkConfig;
        }

        vm.startBroadcast(FOUNDRY_DEFAULT_WALLET);
        EntryPoint entryPoint = new EntryPoint();
        vm.stopBroadcast();

        localNetworkConfig = NetworkConfig({
            entryPoint: address(entryPoint), // Replace with actual mock entry point if deployed
            account: FOUNDRY_DEFAULT_WALLET
        });
        return localNetworkConfig;
    }

    function getArbMainnetConfig() public pure returns (NetworkConfig memory) {
        return NetworkConfig({entryPoint: 0x0000000071727De22E5E9d8BAf0edAc6f37da032, account: BURNER_WALLET});
    }

    function getConfig() external returns (NetworkConfig memory config) {
        if (block.chainid == LOCAL_CHAIN_ID) {
            return getOrCreateAnvilEthConfig();
        }
        if (networks[block.chainid].account != address(0)) {
            return networks[block.chainid];
        }
        console.log(block.chainid);

        revert HelperConfig__InvalidChainId();
    }
}
