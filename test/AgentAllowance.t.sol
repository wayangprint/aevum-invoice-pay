// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {InvoicePay} from "../src/InvoicePay.sol";
import {AgentAllowance} from "../src/AgentAllowance.sol";
import {MockTUSD8} from "../src/MockTUSD8.sol";

contract AgentAllowanceTest is Test {
    InvoicePay invoicePay;
    AgentAllowance allowance;
    MockTUSD8 token;
    address merchant = address(0x1001);
    address payer = address(0x1002);
    address payee = address(0x1003);
    address agent = address(0x1004);
    address stranger = address(0x1005);

    uint256 constant AMOUNT = 25_000_000; // 25 tUSD8
    uint256 constant MAX_PER_INVOICE = 50_000_000; // 50 tUSD8
    uint256 constant TOTAL_CAP = 100_000_000; // 100 tUSD8

    function setUp() public {
        token = new MockTUSD8();
        invoicePay = new InvoicePay(address(token), address(this));
        allowance = new AgentAllowance(address(invoicePay));
        invoicePay.setAgentAllowance(address(allowance));
        token.mint(payer, 10_000_000_000); // 10.000 tUSD8
        // Payer approves InvoicePay (the contract that pulls the funds).
        vm.prank(payer);
        token.approve(address(invoicePay), type(uint256).max);
    }

    function _createInvoice(uint256 amount) internal returns (uint256) {
        vm.prank(merchant);
        return invoicePay.createInvoice(payee, amount, block.timestamp + 7 days, keccak256("memo"));
    }

    function _grant() internal {
        vm.prank(payer);
        allowance.grantAllowance(agent, MAX_PER_INVOICE, TOTAL_CAP, block.timestamp + 30 days);
    }

    function test_GrantAndPayViaAgent() public {
        uint256 id = _createInvoice(AMOUNT);
        _grant();
        uint256 payeeBefore = token.balanceOf(payee);
        vm.prank(agent);
        allowance.payInvoiceAsAgent(payer, id);
        assertEq(token.balanceOf(payee), payeeBefore + AMOUNT);
        assertTrue(invoicePay.getInvoice(id).paid);
        assertEq(allowance.remainingAllowance(payer, agent), TOTAL_CAP - AMOUNT);
    }

    function test_AgentPayOverMaxPerInvoiceReverts() public {
        uint256 id = _createInvoice(MAX_PER_INVOICE + 1);
        _grant();
        vm.prank(agent);
        vm.expectRevert(AgentAllowance.ExceedsMaxPerInvoice.selector);
        allowance.payInvoiceAsAgent(payer, id);
    }

    function test_AgentPayOverTotalCapReverts() public {
        // Two invoices of 50 (cap 100) succeed; a third of 25 would exceed the cap.
        uint256 id1 = _createInvoice(MAX_PER_INVOICE);
        uint256 id2 = _createInvoice(MAX_PER_INVOICE);
        uint256 id3 = _createInvoice(AMOUNT);
        _grant();
        vm.prank(agent);
        allowance.payInvoiceAsAgent(payer, id1);
        vm.prank(agent);
        allowance.payInvoiceAsAgent(payer, id2);
        assertEq(allowance.remainingAllowance(payer, agent), 0);
        vm.prank(agent);
        vm.expectRevert(AgentAllowance.ExceedsTotalCap.selector);
        allowance.payInvoiceAsAgent(payer, id3);
    }

    function test_AgentPayExpiredAllowanceReverts() public {
        uint256 id = _createInvoice(AMOUNT);
        _grant();
        vm.warp(block.timestamp + 30 days + 1);
        vm.prank(agent);
        vm.expectRevert(AgentAllowance.AllowanceExpired.selector);
        allowance.payInvoiceAsAgent(payer, id);
        assertEq(allowance.remainingAllowance(payer, agent), 0);
    }

    function test_RevokeBlocksAgent() public {
        uint256 id = _createInvoice(AMOUNT);
        _grant();
        vm.prank(payer);
        allowance.revokeAllowance(agent);
        vm.prank(agent);
        vm.expectRevert(AgentAllowance.AllowanceNotFound.selector);
        allowance.payInvoiceAsAgent(payer, id);
    }

    function test_StrangerCannotUseAllowance() public {
        uint256 id = _createInvoice(AMOUNT);
        _grant();
        vm.prank(stranger);
        vm.expectRevert(AgentAllowance.AllowanceNotFound.selector);
        allowance.payInvoiceAsAgent(payer, id);
    }

    function test_GrantInvalidParamsRevert() public {
        vm.prank(payer);
        vm.expectRevert(AgentAllowance.InvalidAgent.selector);
        allowance.grantAllowance(address(0), MAX_PER_INVOICE, TOTAL_CAP, block.timestamp + 1 days);
        vm.prank(payer);
        vm.expectRevert(AgentAllowance.InvalidAgent.selector);
        allowance.grantAllowance(payer, MAX_PER_INVOICE, TOTAL_CAP, block.timestamp + 1 days);
        vm.prank(payer);
        vm.expectRevert(AgentAllowance.InvalidAllowanceParams.selector);
        allowance.grantAllowance(agent, 0, TOTAL_CAP, block.timestamp + 1 days);
        vm.prank(payer);
        vm.expectRevert(AgentAllowance.InvalidAllowanceParams.selector);
        allowance.grantAllowance(agent, MAX_PER_INVOICE, MAX_PER_INVOICE - 1, block.timestamp + 1 days);
        vm.prank(payer);
        vm.expectRevert(AgentAllowance.InvalidAllowanceParams.selector);
        allowance.grantAllowance(agent, MAX_PER_INVOICE, TOTAL_CAP, block.timestamp);
    }

    function test_PayInvoiceForDirectlyReverts() public {
        uint256 id = _createInvoice(AMOUNT);
        vm.prank(agent);
        vm.expectRevert(InvoicePay.NotAgentAllowance.selector);
        invoicePay.payInvoiceFor(payer, id);
    }

    function test_GrantOverwriteResetsSpent() public {
        uint256 id1 = _createInvoice(AMOUNT);
        _grant();
        vm.prank(agent);
        allowance.payInvoiceAsAgent(payer, id1);
        assertEq(allowance.remainingAllowance(payer, agent), TOTAL_CAP - AMOUNT);
        vm.prank(payer);
        allowance.grantAllowance(agent, MAX_PER_INVOICE, TOTAL_CAP, block.timestamp + 30 days);
        assertEq(allowance.remainingAllowance(payer, agent), TOTAL_CAP);
    }

    function test_SetAgentAllowanceTwiceReverts() public {
        AgentAllowance other = new AgentAllowance(address(invoicePay));
        vm.expectRevert(InvoicePay.AgentAllowanceAlreadySet.selector);
        invoicePay.setAgentAllowance(address(other));
    }
}
