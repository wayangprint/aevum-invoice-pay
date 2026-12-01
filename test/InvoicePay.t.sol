// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {InvoicePay} from "../src/InvoicePay.sol";
import {MockTUSD8} from "../src/MockTUSD8.sol";

contract InvoicePayTest is Test {
    InvoicePay invoicePay;
    MockTUSD8 token;
    address merchant = address(0x1001);
    address payer = address(0x1002);
    address payee = address(0x1003);

    uint256 constant AMOUNT = 25_000_000; // 25 tUSD8 (6 decimals)
    bytes32 constant MEMO = keccak256("Desain logo");

    function setUp() public {
        token = new MockTUSD8();
        invoicePay = new InvoicePay(address(token), address(this));
        token.mint(payer, 1_000_000_000); // 1000 tUSD8
    }

    function _createInvoice() internal returns (uint256) {
        vm.prank(merchant);
        return invoicePay.createInvoice(payee, AMOUNT, block.timestamp + 7 days, MEMO);
    }

    function test_CreateInvoice() public {
        uint256 id = _createInvoice();
        assertEq(id, 0);
        InvoicePay.Invoice memory inv = invoicePay.getInvoice(id);
        assertEq(inv.creator, merchant);
        assertEq(inv.payee, payee);
        assertEq(inv.amount, AMOUNT);
        assertEq(inv.memoHash, MEMO);
        assertFalse(inv.paid);
        assertFalse(inv.cancelled);
        assertTrue(invoicePay.isPayable(id));
    }

    function test_PayInvoice() public {
        uint256 id = _createInvoice();
        vm.prank(payer);
        token.approve(address(invoicePay), AMOUNT);
        uint256 payeeBefore = token.balanceOf(payee);
        vm.prank(payer);
        invoicePay.payInvoice(id);
        InvoicePay.Invoice memory inv = invoicePay.getInvoice(id);
        assertTrue(inv.paid);
        assertEq(token.balanceOf(payee), payeeBefore + AMOUNT);
        assertEq(token.balanceOf(address(invoicePay)), 0); // no funds left in contract
        assertFalse(invoicePay.isPayable(id));
    }

    function test_DoublePayReverts() public {
        uint256 id = _createInvoice();
        vm.prank(payer);
        token.approve(address(invoicePay), AMOUNT * 2);
        vm.prank(payer);
        invoicePay.payInvoice(id);
        vm.prank(payer);
        vm.expectRevert(InvoicePay.InvoiceAlreadyPaid.selector);
        invoicePay.payInvoice(id);
    }

    function test_ExpiredInvoiceReverts() public {
        uint256 id = _createInvoice();
        vm.warp(block.timestamp + 7 days + 1);
        vm.prank(payer);
        token.approve(address(invoicePay), AMOUNT);
        vm.prank(payer);
        vm.expectRevert(InvoicePay.InvoiceExpired.selector);
        invoicePay.payInvoice(id);
        assertFalse(invoicePay.isPayable(id));
    }

    function test_CancelInvoice() public {
        uint256 id = _createInvoice();
        vm.prank(merchant);
        invoicePay.cancelInvoice(id);
        InvoicePay.Invoice memory inv = invoicePay.getInvoice(id);
        assertTrue(inv.cancelled);
        vm.prank(payer);
        token.approve(address(invoicePay), AMOUNT);
        vm.prank(payer);
        vm.expectRevert(InvoicePay.InvoiceAlreadyCancelled.selector);
        invoicePay.payInvoice(id);
    }

    function test_CancelByNonCreatorReverts() public {
        uint256 id = _createInvoice();
        vm.prank(payer);
        vm.expectRevert(InvoicePay.NotCreator.selector);
        invoicePay.cancelInvoice(id);
    }

    function test_CancelPaidInvoiceReverts() public {
        uint256 id = _createInvoice();
        vm.prank(payer);
        token.approve(address(invoicePay), AMOUNT);
        vm.prank(payer);
        invoicePay.payInvoice(id);
        vm.prank(merchant);
        vm.expectRevert(InvoicePay.InvoiceAlreadyPaid.selector);
        invoicePay.cancelInvoice(id);
    }

    function test_CreateZeroAmountReverts() public {
        vm.prank(merchant);
        vm.expectRevert(InvoicePay.InvalidAmount.selector);
        invoicePay.createInvoice(payee, 0, block.timestamp + 1 days, MEMO);
    }

    function test_CreatePastExpiryReverts() public {
        vm.prank(merchant);
        vm.expectRevert(InvoicePay.InvalidExpiry.selector);
        invoicePay.createInvoice(payee, AMOUNT, block.timestamp, MEMO);
    }

    function test_CreateZeroPayeeReverts() public {
        vm.prank(merchant);
        vm.expectRevert(InvoicePay.InvalidPayee.selector);
        invoicePay.createInvoice(address(0), AMOUNT, block.timestamp + 1 days, MEMO);
    }

    function test_PayNonexistentReverts() public {
        vm.prank(payer);
        vm.expectRevert(InvoicePay.InvoiceNotFound.selector);
        invoicePay.payInvoice(999);
    }

    function test_PayWithoutApprovalReverts() public {
        uint256 id = _createInvoice();
        vm.prank(payer);
        vm.expectRevert();
        invoicePay.payInvoice(id);
    }
}
