# ProxyRelay

Delegated on-chain voting with power-of-attorney logic for the Stacks blockchain.

ProxyRelay enables remote shareholder participation through delegated on-chain voting. Shareholders can grant proxy authority to delegates who vote on their behalf, with full revocation support and transparent tallying. Built in Clarity for the Stacks ecosystem.

## Table of Contents

- [Features](#features)
- [Architecture Overview](#architecture-overview)
- [Getting Started](#getting-started)
- [Contract Functions](#contract-functions)
  - [Admin / Shareholder Management](#admin--shareholder-management)
  - [Delegation (Power of Attorney)](#delegation-power-of-attorney)
  - [Proposal Management](#proposal-management)
  - [Voting](#voting)
  - [Read-Only Functions](#read-only-functions)
- [Error Reference](#error-reference)
- [Usage Examples](#usage-examples)
- [Deployment](#deployment)
- [Security Considerations](#security-considerations)
- [License](#license)

---

## Features

- **Shareholder Registry** -- Admin-managed registry of shareholders with configurable share counts and active/inactive status.
- **Proxy Delegation** -- Shareholders can delegate their voting power to a trusted delegate, implementing on-chain power-of-attorney logic.
- **Revocable Delegations** -- Delegations can be revoked at any time by the grantor, restoring direct voting capability.
- **Proposal Lifecycle** -- Full proposal lifecycle management: creation, time-bounded voting windows, and closure.
- **Weighted Voting** -- Votes are weighted by share count, ensuring proportional representation.
- **Quorum Enforcement** -- Each proposal defines a minimum vote threshold that must be met for the result to be considered valid.
- **Double-Vote Prevention** -- The contract prevents a shareholder from voting more than once on any proposal, whether directly or through a delegate.
- **Transparent Tallying** -- All vote tallies and proposal results are publicly readable on-chain.

---

## Architecture Overview

```
+------------------+          +------------------+
|   Shareholders   |---owns-->|     Shares       |
+------------------+          +------------------+
        |
        |  delegate-vote / revoke-delegation
        v
+------------------+          +------------------+
|   Delegations    |---maps-->|    Delegates     |
+------------------+          +------------------+
                                      |
                vote / vote-as-proxy  |
                                      v
+------------------+          +------------------+
|    Proposals     |<--tallied|     Votes        |
+------------------+          +------------------+
```

**Roles:**

| Role | Description |
|------|-------------|
| Contract Owner | The deployer (`tx-sender` at deploy time). Has exclusive authority to register shareholders, manage shares, and create/close proposals. |
| Shareholder | A registered principal with a non-zero share count. Can vote directly or delegate voting power. |
| Delegate | Any principal granted proxy authority by a shareholder. Can cast votes on the grantor's behalf. |

---

## Getting Started

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) (v2.0 or later)
- [Stacks CLI](https://docs.stacks.co/references/stacks-cli) (for mainnet/testnet deployment)
- Node.js 18+ (optional, for scripting interactions)

### Installation

1. Install Clarinet if you have not already:

```bash
brew install clarinet
```

Or via cargo:

```bash
cargo install clarinet-cli
```

2. Create a new Clarinet project:

```bash
clarinet new proxy-relay
cd proxy-relay
```

3. Add the contract to your project. Place the Clarity source file at:

```
contracts/proxy-relay.clar
```

4. Register the contract in `Clarinet.toml` under the `[contracts]` section:

```toml
[contracts.proxy-relay]
path = "contracts/proxy-relay.clar"
clarity_version = 2
epoch = 2.5
```

5. Validate the contract compiles without errors:

```bash
clarinet check
```

6. Launch the local development console:

```bash
clarinet console
```

---

## Contract Functions

### Admin / Shareholder Management

These functions are restricted to the contract owner (deployer).

#### `register-shareholder`

```clarity
(define-public (register-shareholder (who principal) (shares uint)) (response bool uint))
```

| Parameter | Type | Description |
|-----------|------|-------------|
| `who` | `principal` | The principal address to register as a shareholder. |
| `shares` | `uint` | The number of shares to assign. Must be greater than zero. |

Registers a new shareholder with the specified share count. Fails if the principal is already registered or if the share count is zero. Increments the global `total-shares` counter.

**Returns:** `(ok true)` on success.

---

#### `update-shares`

```clarity
(define-public (update-shares (who principal) (new-shares uint)) (response bool uint))
```

| Parameter | Type | Description |
|-----------|------|-------------|
| `who` | `principal` | The principal address of an existing shareholder. |
| `new-shares` | `uint` | The updated share count. Must be greater than zero. |

Updates the share count for an existing shareholder. Adjusts the global `total-shares` counter to reflect the difference. Does not affect active delegations.

**Returns:** `(ok true)` on success.

---

#### `deactivate-shareholder`

```clarity
(define-public (deactivate-shareholder (who principal)) (response bool uint))
```

| Parameter | Type | Description |
|-----------|------|-------------|
| `who` | `principal` | The principal address of the shareholder to deactivate. |

Deactivates a shareholder, setting their status to inactive. Their shares are subtracted from `total-shares`, and any active delegation is removed. The shareholder record is preserved but they can no longer vote or delegate.

**Returns:** `(ok true)` on success.

---

### Delegation (Power of Attorney)

#### `delegate-vote`

```clarity
(define-public (delegate-vote (delegate principal)) (response bool uint))
```

| Parameter | Type | Description |
|-----------|------|-------------|
| `delegate` | `principal` | The principal to grant proxy voting authority to. |

Grants proxy voting power to the specified delegate. The caller must be an active shareholder with shares greater than zero. A shareholder may only have one active delegation at a time and cannot delegate to themselves. The delegation records the block height at which it was granted.

**Returns:** `(ok true)` on success.

---

#### `revoke-delegation`

```clarity
(define-public (revoke-delegation) (response bool uint))
```

*No parameters.* Called by the shareholder (grantor) to revoke their current delegation. Fails if no delegation exists.

**Returns:** `(ok true)` on success.

---

### Proposal Management

These functions are restricted to the contract owner.

#### `create-proposal`

```clarity
(define-public (create-proposal
    (title (string-ascii 80))
    (description (string-ascii 256))
    (duration uint)
    (quorum uint))
  (response uint uint))
```

| Parameter | Type | Description |
|-----------|------|-------------|
| `title` | `string-ascii 80` | Short title for the proposal. |
| `description` | `string-ascii 256` | Detailed description of the proposal. |
| `duration` | `uint` | Length of the voting window in Stacks blocks. Must be greater than zero. |
| `quorum` | `uint` | Minimum total weighted votes required for the result to be considered valid. |

Creates a new proposal with status `STATUS_ACTIVE`. The voting window begins at the current block height and ends at `current-height + duration`. The proposal ID is auto-incremented.

**Returns:** `(ok <proposal-id>)` on success, where `<proposal-id>` is the new proposal's numeric identifier.

---

#### `close-proposal`

```clarity
(define-public (close-proposal (proposal-id uint)) (response bool uint))
```

| Parameter | Type | Description |
|-----------|------|-------------|
| `proposal-id` | `uint` | The ID of the proposal to close. |

Closes an active proposal after its voting window has expired. The proposal's `end-height` must be less than or equal to the current block height. Sets the proposal status to `STATUS_CLOSED`.

**Returns:** `(ok true)` on success.

---

### Voting

#### `vote`

```clarity
(define-public (vote (proposal-id uint) (in-favor bool)) (response bool uint))
```

| Parameter | Type | Description |
|-----------|------|-------------|
| `proposal-id` | `uint` | The ID of the proposal to vote on. |
| `in-favor` | `bool` | `true` to vote in favor, `false` to vote against. |

Casts a direct vote on the specified proposal. The caller must be an active shareholder who has not already voted (directly or via proxy) on the proposal. The vote is weighted by the caller's share count and the proposal tallies are updated accordingly.

**Returns:** `(ok true)` on success.

---

#### `vote-as-proxy`

```clarity
(define-public (vote-as-proxy (proposal-id uint) (grantor principal) (in-favor bool)) (response bool uint))
```

| Parameter | Type | Description |
|-----------|------|-------------|
| `proposal-id` | `uint` | The ID of the proposal to vote on. |
| `grantor` | `principal` | The shareholder who delegated their voting power to the caller. |
| `in-favor` | `bool` | `true` to vote in favor, `false` to vote against. |

Casts a proxy vote on behalf of a grantor. The caller must be the registered delegate for the specified grantor. The vote is recorded under the grantor's identity and weighted by the grantor's share count. Prevents double-voting: if the grantor has already voted (directly or through another prior delegate relationship), the call fails.

**Returns:** `(ok true)` on success.

---

### Read-Only Functions

#### `get-proposal`

```clarity
(define-read-only (get-proposal (proposal-id uint))
  (optional { title, description, proposer, status, votes-for, votes-against, start-height, end-height, quorum }))
```

Returns the full proposal record for the given ID, or `none` if not found.

---

#### `get-proposal-count`

```clarity
(define-read-only (get-proposal-count) uint)
```

Returns the current proposal counter (the ID of the most recently created proposal).

---

#### `get-shareholder`

```clarity
(define-read-only (get-shareholder (who principal))
  (optional { shares: uint, active: bool }))
```

Returns the shareholder record for the given principal, or `none` if not registered.

---

#### `get-total-shares`

```clarity
(define-read-only (get-total-shares) uint)
```

Returns the total number of shares held by all active shareholders.

---

#### `get-delegation`

```clarity
(define-read-only (get-delegation (who principal))
  (optional { delegate: principal, granted-at: uint }))
```

Returns the active delegation record for the given shareholder, or `none` if no delegation exists.

---

#### `get-vote`

```clarity
(define-read-only (get-vote (proposal-id uint) (voter principal))
  (optional { in-favor: bool, power: uint }))
```

Returns the vote record for a specific shareholder on a specific proposal, or `none` if they have not voted.

---

#### `has-quorum`

```clarity
(define-read-only (has-quorum (proposal-id uint)) (response bool uint))
```

Returns `(ok true)` if the total votes cast (for + against) meet or exceed the proposal's quorum threshold, `(ok false)` otherwise. Returns `ERR_PROPOSAL_NOT_FOUND` if the proposal does not exist.

---

#### `get-proposal-result`

```clarity
(define-read-only (get-proposal-result (proposal-id uint))
  (response { passed: bool, votes-for: uint, votes-against: uint, quorum-met: bool } uint))
```

Returns the final result of a closed proposal, including whether it passed, the vote tallies, and whether quorum was met. Returns `ERR_PROPOSAL_STILL_ACTIVE` if the proposal has not been closed, or `ERR_PROPOSAL_NOT_FOUND` if it does not exist.

---

## Error Reference

| Code | Constant | Description |
|------|----------|-------------|
| `u100` | `ERR_NOT_AUTHORIZED` | Caller is not the contract owner. |
| `u101` | `ERR_PROPOSAL_NOT_FOUND` | No proposal exists with the given ID. |
| `u102` | `ERR_PROPOSAL_NOT_ACTIVE` | The proposal is not in active status. |
| `u103` | `ERR_ALREADY_VOTED` | The shareholder has already voted on this proposal. |
| `u104` | `ERR_NO_VOTING_POWER` | The principal has zero shares or is not an active shareholder. |
| `u105` | `ERR_PROPOSAL_EXPIRED` | The voting window for this proposal has ended. |
| `u106` | `ERR_INVALID_DELEGATION` | The caller is not the registered delegate for the specified grantor. |
| `u107` | `ERR_SELF_DELEGATION` | A shareholder cannot delegate voting power to themselves. |
| `u108` | `ERR_ALREADY_DELEGATED` | The shareholder already has an active delegation. Revoke it first. |
| `u109` | `ERR_NO_DELEGATION` | No active delegation exists to revoke. |
| `u110` | `ERR_SHAREHOLDER_EXISTS` | The principal is already registered as a shareholder. |
| `u111` | `ERR_NOT_SHAREHOLDER` | The principal is not a registered shareholder. |
| `u112` | `ERR_INVALID_INPUT` | An input parameter is invalid (e.g., zero shares, zero duration). |
| `u113` | `ERR_PROPOSAL_STILL_ACTIVE` | The proposal voting window has not ended yet. |

---

## Usage Examples

All examples use the Clarinet console (`clarinet console`). The deployer address is assumed to be the contract owner.

### Register shareholders

```clarity
(contract-call? .proxy-relay register-shareholder 'ST1SHAREHOLDER1 u100)
;; (ok true)

(contract-call? .proxy-relay register-shareholder 'ST2SHAREHOLDER2 u50)
;; (ok true)
```

### Delegate voting power

As `ST1SHAREHOLDER1`:

```clarity
(contract-call? .proxy-relay delegate-vote 'ST3DELEGATE1)
;; (ok true)
```

### Create a proposal

As the contract owner:

```clarity
(contract-call? .proxy-relay create-proposal
  "Increase dividend payout"
  "Proposal to increase the quarterly dividend payout by 15 percent."
  u1440
  u100)
;; (ok u1)
```

This creates proposal ID `u1` with a voting window of 1440 blocks and a quorum of 100 shares.

### Vote directly

As `ST2SHAREHOLDER2` (who has not delegated):

```clarity
(contract-call? .proxy-relay vote u1 true)
;; (ok true)
```

### Vote as proxy

As `ST3DELEGATE1` (delegate for `ST1SHAREHOLDER1`):

```clarity
(contract-call? .proxy-relay vote-as-proxy u1 'ST1SHAREHOLDER1 true)
;; (ok true)
```

### Check results

```clarity
(contract-call? .proxy-relay get-proposal u1)
;; (some { title: "Increase dividend payout", ..., votes-for: u150, votes-against: u0, ... })

(contract-call? .proxy-relay has-quorum u1)
;; (ok true)
```

### Close a proposal and get results

After the voting window has elapsed, as the contract owner:

```clarity
(contract-call? .proxy-relay close-proposal u1)
;; (ok true)

(contract-call? .proxy-relay get-proposal-result u1)
;; (ok { passed: true, votes-for: u150, votes-against: u0, quorum-met: true })
```

---

## Deployment

### Local Development (Devnet)

1. Start the local Clarinet devnet:

```bash
clarinet devnet start
```

2. The contract will be automatically deployed according to your `Clarinet.toml` and deployment plans.

### Testnet Deployment

1. Configure your `settings/Testnet.toml` with your testnet account credentials:

```toml
[accounts.deployer]
mnemonic = "<your-testnet-mnemonic>"
```

2. Generate the deployment plan:

```bash
clarinet deployments generate --testnet
```

3. Review the generated plan in `deployments/default.testnet-plan.yaml` and confirm the contract deployment entry.

4. Apply the deployment:

```bash
clarinet deployments apply --testnet
```

5. Monitor the transaction on the [Stacks Explorer](https://explorer.stacks.co/?chain=testnet) to confirm deployment.

### Mainnet Deployment

1. Configure your `settings/Mainnet.toml` with your mainnet account:

```toml
[accounts.deployer]
mnemonic = "<your-mainnet-mnemonic>"
```

2. Generate and review the mainnet deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Carefully review `deployments/default.mainnet-plan.yaml`. Verify the deployer address, contract name, and associated costs.

4. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

**Important:** The deployer address becomes the permanent `CONTRACT_OWNER`. This address will have exclusive admin rights for shareholder management and proposal creation. Ensure you deploy from a secure, controlled wallet.

---

## Security Considerations

- **Admin Centralization** -- All shareholder management and proposal lifecycle functions are restricted to the single `CONTRACT_OWNER` (the deployer). There is no ownership transfer mechanism. If the deployer key is compromised, the entire contract administration is at risk.
- **No Delegation Chain** -- Delegations are single-depth only. A delegate cannot re-delegate the shares they have been granted. This prevents circular delegation attacks.
- **Vote Finality** -- Once cast, a vote cannot be changed or withdrawn. Ensure correctness before submitting.
- **Block Height Timing** -- Voting windows are defined by Stacks block heights, not wall-clock time. Block production cadence can vary.
- **No Token Standard** -- Shares are internally tracked integers, not SIP-010 tokens. They are not transferable between shareholders without admin intervention.
- **Quorum is Advisory** -- The contract tracks quorum status but does not enforce automatic execution. The admin must close proposals manually after the voting window expires.

---

## License

This project is provided as-is. Specify your preferred license in the project repository.