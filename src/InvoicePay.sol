// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/// @title InvoicePay — on-chain stablecoin invoices (Aevum Invoice Pay)
/// @notice Merchant creates an invoice in tUSD8; the payer approves this contract
///         and pays with payInvoice(id). Funds only transit within a single
///         transaction (transferFrom payer → contract → payee); the contract never
///         holds user funds between transactions.
/// @dev Built for the Aevum Builder Challenge #1 (QDay Aevum testnet, chain 44005).
///      The token address is set at construction so tests can use a mock while
///      testnet deployment uses the real tUSD8.
contract InvoicePay is ReentrancyGuard, Ownable {
    using SafeERC20 for IERC20;

    IERC20 public immutable token;
    address public agentAllowance;

    struct Invoice {
        address creator;
        address payee;
        uint256 amount;
        uint256 expiry;
        bytes32 memoHash;
        bool paid;
        bool cancelled;
    }

    uint256 public invoiceCount;
    mapping(uint256 => Invoice) private _invoices;

    event InvoiceCreated(
        uint256 indexed id,
        address indexed creator,
        address indexed payee,
        uint256 amount,
        uint256 expiry,
        bytes32 memoHash
    );
    event InvoicePaid(uint256 indexed id, address indexed payer, address indexed payee, uint256 amount);
    event InvoiceCancelled(uint256 indexed id, address indexed creator);
    event AgentAllowanceSet(address indexed agentAllowance);

    error InvoiceNotFound();
    error InvoiceAlreadyPaid();
    error InvoiceAlreadyCancelled();
    error InvoiceExpired();
    error InvalidPayee();
    error InvalidAmount();
    error InvalidExpiry();
    error NotCreator();
    error NotAgentAllowance();
    error AgentAllowanceAlreadySet();
    error InvalidAgentAllowance();

    constructor(address token_, address owner_) Ownable(owner_) {
        require(token_ != address(0), "InvoicePay: zero token");
        token = IERC20(token_);
    }

    /// @notice One-time wiring of the AgentAllowance contract (owner only).
    function setAgentAllowance(address agentAllowance_) external onlyOwner {
        if (agentAllowance != address(0)) revert AgentAllowanceAlreadySet();
        if (agentAllowance_ == address(0)) revert InvalidAgentAllowance();
        agentAllowance = agentAllowance_;
        emit AgentAllowanceSet(agentAllowance_);
    }

    /// @notice Create an invoice. `expiry` must be in the future; `memoHash` is
    ///         keccak256 of the invoice memo/description (stored as hash only).
    function createInvoice(address payee, uint256 amount, uint256 expiry, bytes32 memoHash)
        external
        returns (uint256 id)
    {
        if (payee == address(0)) revert InvalidPayee();
        if (amount == 0) revert InvalidAmount();
        if (expiry <= block.timestamp) revert InvalidExpiry();
        id = invoiceCount++;
        _invoices[id] = Invoice({
            creator: msg.sender,
            payee: payee,
            amount: amount,
            expiry: expiry,
            memoHash: memoHash,
            paid: false,
            cancelled: false
        });
        emit InvoiceCreated(id, msg.sender, payee, amount, expiry, memoHash);
    }

    /// @notice Pay an invoice directly. Caller must have approved `amount` of the
    ///         token to this contract first.
    function payInvoice(uint256 id) external nonReentrant {
        _pay(msg.sender, id);
    }

    /// @notice Pay an invoice on behalf of `payer`. Only the wired AgentAllowance
    ///         contract may call this — a direct call from anyone else reverts, so
    ///         a payer's approval to this contract cannot be drained by strangers.
    function payInvoiceFor(address payer, uint256 id) external nonReentrant {
        if (msg.sender != agentAllowance) revert NotAgentAllowance();
        _pay(payer, id);
    }

    function _pay(address payer, uint256 id) internal {
        if (id >= invoiceCount) revert InvoiceNotFound();
        Invoice storage invoice = _invoices[id];
        if (invoice.paid) revert InvoiceAlreadyPaid();
        if (invoice.cancelled) revert InvoiceAlreadyCancelled();
        if (block.timestamp > invoice.expiry) revert InvoiceExpired();
        invoice.paid = true;
        emit InvoicePaid(id, payer, invoice.payee, invoice.amount);
        token.safeTransferFrom(payer, address(this), invoice.amount);
        token.safeTransfer(invoice.payee, invoice.amount);
    }

    /// @notice Cancel an unpaid invoice. Only its creator.
    function cancelInvoice(uint256 id) external {
        if (id >= invoiceCount) revert InvoiceNotFound();
        Invoice storage invoice = _invoices[id];
        if (invoice.paid) revert InvoiceAlreadyPaid();
        if (invoice.cancelled) revert InvoiceAlreadyCancelled();
        if (msg.sender != invoice.creator) revert NotCreator();
        invoice.cancelled = true;
        emit InvoiceCancelled(id, msg.sender);
    }

    function getInvoice(uint256 id) external view returns (Invoice memory) {
        if (id >= invoiceCount) revert InvoiceNotFound();
        return _invoices[id];
    }

    /// @notice True if the invoice can still be paid right now.
    function isPayable(uint256 id) external view returns (bool) {
        if (id >= invoiceCount) return false;
        Invoice storage invoice = _invoices[id];
        return !invoice.paid && !invoice.cancelled && block.timestamp <= invoice.expiry;
    }
}
