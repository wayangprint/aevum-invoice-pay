// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {PayeeRegistry} from "../src/PayeeRegistry.sol";
import {InvoicePay} from "../src/InvoicePay.sol";
import {AgentAllowance} from "../src/AgentAllowance.sol";

/// @notice Deploy Aevum Invoice Pay to the QDay Aevum testnet (chain 44005).
/// @dev Simulation only by default — run WITHOUT --broadcast:
///      forge script script/Deploy.s.sol --rpc-url aevum
///      Real deploy (needs tQDAY gas + a funded deployer key — DO NOT run until
///      testnet tokens are available):
///      DEPLOYER_PRIVATE_KEY=0x... forge script script/Deploy.s.sol --rpc-url aevum --broadcast
///      Source verification (Blockscout):
///      forge verify-contract --chain-id 44005 --verifier blockscout <address> <Contract>
///      After deployment, fund the deployer with tUSD8 and test the demo flow.
contract Deploy is Script {
    address constant TUSD8 = 0x456569838f1d43009A91ebA4263147Afd7233483;

    function run() external {
        uint256 deployerKey = vm.envUint("DEPLOYER_PRIVATE_KEY");
        address deployer = vm.addr(deployerKey);
        vm.startBroadcast(deployerKey);

        PayeeRegistry registry = new PayeeRegistry();
        InvoicePay invoicePay = new InvoicePay(TUSD8, deployer);
        AgentAllowance agentAllowance = new AgentAllowance(address(invoicePay));
        invoicePay.setAgentAllowance(address(agentAllowance));

        vm.stopBroadcast();

        console.log("PayeeRegistry:    ", address(registry));
        console.log("InvoicePay:       ", address(invoicePay));
        console.log("AgentAllowance:   ", address(agentAllowance));
        console.log("tUSD8:            ", TUSD8);
        console.log("Deployer (owner): ", deployer);
    }
}
