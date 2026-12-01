# Aevum Invoice Pay

On-chain stablecoin invoicing for freelancers and small businesses on the QDay
Aevum testnet — built for **Aevum Builder Challenge #1** (DoraHacks QDay).

A merchant issues an invoice in tUSD8 on-chain, the payer verifies the payee's
name before paying (**Confirmation of Payee**), and a payment agent (script) can
pay invoices on the payer's behalf inside strict bounds (**scoped allowance**:
max per invoice, total cap, expiry, instant revoke).

**Status (25 Nov 2026):** core contracts + 30/30 forge tests green. Testnet
deployment is **pending testnet tokens** (tQDAY gas + tUSD8) — see
[Blockers](#blockers). The deploy script has been verified by dry-run simulation
against the live Aevum RPC.

## Contracts

| Contract | Purpose |
|---|---|
| `src/PayeeRegistry.sol` | Minimal name → address registry. `register(name)`, `resolve(address) → name`, reverse lookup `addressOf(name)`. Names are unique. **Own implementation — NOT the official ERC-8004 registry** (QDay has not published one). |
| `src/InvoicePay.sol` | Create invoice (payee, tUSD8 amount, expiry, memo hash). Pay via `approve` + `payInvoice(id)` — the contract pulls the amount from the payer and forwards it to the payee in the same tx. Cancel before payment (creator only). Double-pay, expired-invoice, and zero-amount guards. `ReentrancyGuard`, `SafeERC20`, checks-effects-interactions. The contract never holds user funds between transactions. |
| `src/AgentAllowance.sol` | Payer grants an agent a scoped allowance (max per invoice, total cap, expiry). Agent calls `payInvoiceAsAgent(payer, id)`; the contract checks remaining allowance + expiry + per-invoice cap, deducts, and pays from the payer's funds (payer must approve tUSD8 to `InvoicePay` first). Payer can `revokeAllowance` any time. Full event trail. |
| `src/MockTUSD8.sol` | ERC-20 mock (6 decimals) **for `forge test` only**. Anyone can mint — this is NOT the real tUSD8 and must never be deployed where real value exists. |

Key security properties:

- `InvoicePay.payInvoiceFor` (pull funds from a named payer) can **only** be
  called by the wired `AgentAllowance` contract — a stranger cannot drain a
  payer's approval to `InvoicePay`.
- `AgentAllowance` never touches tokens directly; all token movement goes
  through `InvoicePay`.
- Re-granting an allowance resets `spent` to zero (a fresh grant is a fresh
  budget) — documented, tested.

## Demo flow (end-to-end)

1. Merchant registers a name in `PayeeRegistry` → 2. Merchant creates an
   invoice (e.g. 25 tUSD8, "Desain logo", expiry 7 days) → 3. Payer opens the
   invoice link; the UI shows the verified payee name from the registry +
   amount + expiry (CoP check) → 4a. Payer pays directly (`approve` + `pay`),
   **or** 4b. The payer already granted an allowance to an agent; the agent
   script detects the new invoice and pays it automatically within the cap →
   5. Invoice status "PAID", tx hash + explorer link shown, payment history
   readable from events.

## Setup

```bash
# Foundry 1.9.0 (forge/cast/anvil)
export PATH="$HOME/.foundry/bin:$PATH"

# Dependencies (submodules)
git submodule update --init --recursive
# or: forge install
```

Requirements: Solidity 0.8.24, OpenZeppelin v5.7.0 (submodule),
forge-std v1.17.0 (submodule, tests only).

## Commands

```bash
forge build            # compile
forge test             # unit tests (30 tests, all green)
forge test -vv         # verbose
```

Deploy (testnet) — **do not run until testnet tokens are available**:

```bash
# Dry-run simulation (no broadcast, no tokens needed):
DEPLOYER_PRIVATE_KEY=0x<test-key> forge script script/Deploy.s.sol --rpc-url aevum

# Real deploy (needs tQDAY gas in the deployer wallet):
DEPLOYER_PRIVATE_KEY=0x<your-testnet-key> forge script script/Deploy.s.sol --rpc-url aevum --broadcast
# Verify source on Blockscout:
forge verify-contract --chain-id 44005 --verifier blockscout <address> <Contract>
```

## Testnet

| Item | Value |
|---|---|
| Network | QDay Aevum testnet, chain ID **44005** (`0xABE5`) |
| RPC | https://rpc-test.qday.info |
| Explorer | https://explorer-test.qday.info |
| Gas token | tQDAY (native, 18 decimals) |
| Stablecoin | tUSD8 `0x456569838f1d43009A91ebA4263147Afd7233483` (ERC-20, 6 decimals) |
| Faucet | https://faucet.qday.info — 5 tQDAY/claim, 1×/24h/address; **requires the recipient to hold ~0.0001 ETH or 1 USDT/USDC on Ethereum mainnet** |

### Simulated deployment (dry-run, NOT deployed)

`forge script` dry-run against the live RPC on 25 Nov 2026 (no broadcast, no
tokens spent). These addresses are what a real deployment from the simulation
account would produce — they do **not** exist on-chain yet:

| Contract | Simulated address |
|---|---|
| PayeeRegistry | `0xDc64a140Aa3E981100a9becA4E685f962f0cF6C9` |
| InvoicePay | `0x5FC8d32690cc91D4c39d9d3abcBD16989F875707` |
| AgentAllowance | `0x0165878A594ca255338adfa4d48449f69242Eb8F` |

Estimated gas for the full deployment: ~2,519,476.

## Assumptions & limitations (read before judging)

- **Mock token in tests.** `forge test` uses `MockTUSD8`, not the real tUSD8
  (the real token has no public mint; minting is restricted to its minter
  role). Testnet deployment uses the real tUSD8 address above.
- **Own registry, not ERC-8004.** QDay's docs claim an ERC-8004 registry is
  "live", but no registry address has been published. `PayeeRegistry` is a
  minimal own implementation; it is documented as such and does not claim
  ERC-8004 compliance.
- **No official QDay infrastructure used.** The wiki claims ERC-4337 smart
  accounts, a stablecoin paymaster, session keys, and an x402 facilitator are
  live, but no EntryPoint/paymaster/bundler/facilitator addresses have been
  published. This project therefore implements the equivalent patterns at the
  application-contract level (allowance + expiry + cap, own identity registry)
  with standard Ethereum tooling (Foundry + EVM RPC). It does not depend on
  unpublished QDay infrastructure.
- **No frontend yet.** Phase 2 covers contracts + tests + deploy script. The
  static frontend and agent script are phase 3.
- **Known forge lint warnings (accepted):** `block-timestamp` — expiry logic
  inherently uses `block.timestamp`; day-scale expiries are unaffected by
  second-scale validator variance. `arbitrary-send-erc20` on `payInvoiceFor` —
  the arbitrary `from` is the payer, and the function is restricted to the
  wired `AgentAllowance` contract, which checks the payer's allowance first.
  This is the intended design, not a flaw.

## Blockers

- **Testnet tokens (blocking deployment):** the throwaway wallet cannot claim
  tQDAY from the faucet (mainnet-balance gate; all known wallets hold 0 on
  mainnet) and tUSD8 has no documented acquisition path. Test tokens were
  requested from the QDay committee via the Telegram group on 16 Nov 2026 and
  are still awaited. Deployment + Blockscout verification + live demo will
  proceed as soon as tQDAY + tUSD8 are available.

## Roadmap

- Phase 1 (done, 16 Nov): research + Foundry scaffolding.
- Phase 2 (done, 25 Nov): core contracts, 30 tests, deploy script + dry-run.
- Phase 3 (next): static frontend (GitHub Pages), agent script, demo video,
  README polish; target early submit ~5 Des.
- Phase 4: submit on DoraHacks no later than **11 Des 2026 15:00 WIB**.

## Project links

- Challenge: https://dorahacks.io/hackathon/qday
- Design & research: `../RESEARCH.md` (repo root of the working folder)
- Build report: `../BUILD-REPORT.md`
