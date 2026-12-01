// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @dev Minimal interface used by AgentAllowance. The Invoice struct layout must
///      match InvoicePay.Invoice exactly (same fields, same order).
interface IInvoicePay {
    struct Invoice {
        address creator;
        address payee;
        uint256 amount;
        uint256 expiry;
        bytes32 memoHash;
        bool paid;
        bool cancelled;
    }

    function payInvoiceFor(address payer, uint256 invoiceId) external;
    function getInvoice(uint256 invoiceId) external view returns (Invoice memory);
}

/// @title AgentAllowance — scoped payment allowance for an agent (Aevum Invoice Pay)
/// @notice A payer grants an agent address a bounded allowance: max per invoice,
///         total cap, and expiry. The agent can then pay invoices on the payer's
///         behalf via payInvoiceAsAgent. The payer must approve tUSD8 to the
///         InvoicePay contract first (that contract pulls the funds); this contract
///         only enforces the allowance rules and keeps the audit trail.
/// @dev This is an application-level implementation of the "session key with
///      spending cap" pattern. It is NOT QDay's official session-key / smart-account
///      infrastructure — QDay has not published those addresses.
contract AgentAllowance is ReentrancyGuard {
    IInvoicePay public immutable invoicePay;

    struct Allowance {
        uint256 maxPerInvoice;
        uint256 totalCap;
        uint256 spent;
        uint256 expiry;
        bool exists;
    }

    mapping(address => mapping(address => Allowance)) private _allowances;

    event AllowanceGranted(
        address indexed payer, address indexed agent, uint256 maxPerInvoice, uint256 totalCap, uint256 expiry
    );
    event AllowanceRevoked(address indexed payer, address indexed agent);
    event AgentInvoicePaid(
        uint256 indexed invoiceId,
        address indexed payer,
        address indexed agent,
        uint256 amount,
        uint256 remainingAllowance
    );

    error AllowanceNotFound();
    error AllowanceExpired();
    error ExceedsMaxPerInvoice();
    error ExceedsTotalCap();
    error InvalidAgent();
    error InvalidAllowanceParams();

    constructor(address invoicePay_) {
        require(invoicePay_ != address(0), "AgentAllowance: zero invoicePay");
        invoicePay = IInvoicePay(invoicePay_);
    }

    /// @notice Grant (or overwrite) an allowance for `agent`. Re-granting resets
    ///         `spent` to zero — a fresh grant is a fresh budget.
    function grantAllowance(address agent, uint256 maxPerInvoice, uint256 totalCap, uint256 expiry) external {
        if (agent == address(0) || agent == msg.sender) revert InvalidAgent();
        if (maxPerInvoice == 0 || totalCap < maxPerInvoice || expiry <= block.timestamp) {
            revert InvalidAllowanceParams();
        }
        _allowances[msg.sender][agent] = Allowance({
            maxPerInvoice: maxPerInvoice,
            totalCap: totalCap,
            spent: 0,
            expiry: expiry,
            exists: true
        });
        emit AllowanceGranted(msg.sender, agent, maxPerInvoice, totalCap, expiry);
    }

    /// @notice Revoke an allowance immediately. Any in-flight agent payment reverts.
    function revokeAllowance(address agent) external {
        if (!_allowances[msg.sender][agent].exists) revert AllowanceNotFound();
        delete _allowances[msg.sender][agent];
        emit AllowanceRevoked(msg.sender, agent);
    }

    /// @notice Pay an invoice as an agent, spending the payer's allowance.
    /// @dev Checks allowance (existence, expiry, per-invoice cap, total cap),
    ///      deducts `spent` first, then calls InvoicePay. If the invoice payment
    ///      reverts (already paid / cancelled / expired), the whole transaction
    ///      reverts, including the deduction — atomic.
    function payInvoiceAsAgent(address payer, uint256 invoiceId) external nonReentrant {
        Allowance storage allowance = _allowances[payer][msg.sender];
        if (!allowance.exists) revert AllowanceNotFound();
        if (block.timestamp > allowance.expiry) revert AllowanceExpired();
        IInvoicePay.Invoice memory invoice = invoicePay.getInvoice(invoiceId);
        uint256 amount = invoice.amount;
        if (amount > allowance.maxPerInvoice) revert ExceedsMaxPerInvoice();
        if (allowance.spent + amount > allowance.totalCap) revert ExceedsTotalCap();
        allowance.spent += amount;
        emit AgentInvoicePaid(invoiceId, payer, msg.sender, amount, allowance.totalCap - allowance.spent);
        invoicePay.payInvoiceFor(payer, invoiceId);
    }

    function getAllowance(address payer, address agent) external view returns (Allowance memory) {
        return _allowances[payer][agent];
    }

    /// @notice Remaining spendable amount (0 if no allowance or expired).
    function remainingAllowance(address payer, address agent) external view returns (uint256) {
        Allowance storage a = _allowances[payer][agent];
        if (!a.exists || block.timestamp > a.expiry) return 0;
        return a.totalCap - a.spent;
    }
}
