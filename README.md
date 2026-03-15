# RuleMint

A Clarity smart contract on the Stacks blockchain that governs workplace policy updates, employee handbook ratification, and internal standards evolution through a transparent, on-chain voting and ratification process.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Architecture](#architecture)
- [Contract Functions](#contract-functions)
  - [Admin Management](#admin-management)
  - [Employee Management](#employee-management)
  - [Proposal Lifecycle](#proposal-lifecycle)
  - [Ratification](#ratification)
  - [Emergency Functions](#emergency-functions)
  - [Read-Only Functions](#read-only-functions)
- [Error Codes](#error-codes)
- [Status Codes](#status-codes)
- [Policy Categories](#policy-categories)
- [Voting Parameters](#voting-parameters)
- [Installation](#installation)
- [Deployment](#deployment)
- [Usage Walkthrough](#usage-walkthrough)

---

## Overview

RuleMint replaces opaque, centralized policy management with a fully auditable governance process. Any active employee can submit a policy proposal. Administrators open the proposal for voting. Eligible employees cast weighted votes. Once the voting window closes, an administrator finalizes the result. Proposals that pass the quorum and approval thresholds are ratified into canonical policy records, and every amendment chain is preserved on-chain for full historical traceability.

---

## Features

- **Role-based access control** — A single contract owner manages administrators; administrators manage employees and the proposal lifecycle.
- **Weighted voting** — Each employee carries a configurable vote weight (1-10), allowing organizations to give elevated influence to managers or senior leads.
- **Configurable voting parameters** — Voting period, quorum threshold, and approval threshold are defined as constants and can be adjusted before deployment.
- **Five policy categories** — Handbook, Conduct, Safety, Benefits, and Standards proposals are distinguished at the contract level.
- **Full amendment history** — When a new policy supersedes an existing one, the contract records the amendment chain and deactivates the prior policy.
- **IPFS document linking** — Every proposal and ratified policy stores an IPFS hash pointing to the full off-chain policy document.
- **Emergency controls** — The contract owner can rescind any active policy with a mandatory reason string. Admins and original proposers can cancel draft or active proposals.
- **Pause mechanism** — The contract can be paused by an authorized party, halting all state-changing operations except administrative commands.
- **Transparent result queries** — Read-only functions expose vote tallies, quorum status, approval status, and blocks remaining in the voting window.

---

## Architecture

```
CONTRACT-OWNER
    |
    +-- adds/removes Admins
            |
            +-- enrolls/manages Employees
            |
            +-- opens voting, finalizes proposals, ratifies policies
                    |
                    +-- Active Employees cast votes
```

Data is organized across five primary maps:

| Map | Key | Purpose |
|---|---|---|
| `employees` | `principal` | Tracks eligible voters and their vote weights |
| `admins` | `principal` | Tracks authorized administrators |
| `proposals` | `proposal-id` | Full lifecycle record for each policy proposal |
| `votes` | `proposal-id + voter` | Individual vote records (prevents double voting) |
| `policies` | `policy-id` | Canonical ratified policy records |
| `policy-amendments` | `policy-id + amendment-index` | Amendment chain history |

---

## Contract Functions

### Admin Management

#### `add-admin`

```
(add-admin (new-admin principal)) -> (response bool uint)
```

Grants administrator privileges to a principal. Only the contract owner may call this function. The owner cannot add themselves.

| Parameter | Type | Description |
|---|---|---|
| `new-admin` | `principal` | The address to grant administrator rights |

---

#### `remove-admin`

```
(remove-admin (admin principal)) -> (response bool uint)
```

Revokes administrator privileges from a principal. Only the contract owner may call this function.

| Parameter | Type | Description |
|---|---|---|
| `admin` | `principal` | The address to remove from the admin set |

---

#### `set-paused`

```
(set-paused (paused bool)) -> (response bool uint)
```

Pauses or unpauses the contract. When paused, all public state-changing functions (except this one) return `ERR-NOT-AUTHORIZED`. Callable by the contract owner or any administrator.

| Parameter | Type | Description |
|---|---|---|
| `paused` | `bool` | `true` to pause, `false` to resume |

---

### Employee Management

#### `enroll-employee`

```
(enroll-employee
  (employee   principal)
  (name       (string-ascii 64))
  (department (string-ascii 32))
  (weight     uint)
) -> (response bool uint)
```

Registers a new employee in the system and increments the total eligible voter count. Only authorized callers (owner or admins) may enroll employees. The employee must not already exist in the registry.

| Parameter | Type | Description |
|---|---|---|
| `employee` | `principal` | Stacks address of the employee |
| `name` | `string-ascii 64` | Full name of the employee (non-empty) |
| `department` | `string-ascii 32` | Department or team name |
| `weight` | `uint` | Vote weight, must be between 1 and 10 inclusive |

---

#### `update-employee`

```
(update-employee
  (employee   principal)
  (name       (string-ascii 64))
  (department (string-ascii 32))
  (weight     uint)
) -> (response bool uint)
```

Updates the name, department, and vote weight of an existing employee record. The employee must already exist. Active/inactive status is not affected by this function.

| Parameter | Type | Description |
|---|---|---|
| `employee` | `principal` | Stacks address of the employee to update |
| `name` | `string-ascii 64` | Updated full name (non-empty) |
| `department` | `string-ascii 32` | Updated department name |
| `weight` | `uint` | Updated vote weight, between 1 and 10 inclusive |

---

#### `deactivate-employee`

```
(deactivate-employee (employee principal)) -> (response bool uint)
```

Sets an employee's `active` flag to `false` and decrements the total employee count. Deactivated employees cannot vote. Must be called on a currently active employee.

| Parameter | Type | Description |
|---|---|---|
| `employee` | `principal` | Stacks address of the employee to deactivate |

---

#### `reactivate-employee`

```
(reactivate-employee (employee principal)) -> (response bool uint)
```

Restores an employee's `active` flag to `true` and increments the total employee count. Must be called on a currently inactive employee.

| Parameter | Type | Description |
|---|---|---|
| `employee` | `principal` | Stacks address of the employee to reactivate |

---

### Proposal Lifecycle

#### `submit-proposal`

```
(submit-proposal
  (title       (string-ascii 80))
  (description (string-ascii 512))
  (category    uint)
  (ipfs-hash   (string-ascii 64))
  (supersedes  (optional uint))
) -> (response uint uint)
```

Creates a new policy proposal in `STATUS-DRAFT` state and returns the assigned `proposal-id`. Callable by any active employee or authorized administrator. If `supersedes` is provided, the referenced policy must exist and be currently active.

| Parameter | Type | Description |
|---|---|---|
| `title` | `string-ascii 80` | Short descriptive title for the proposal (non-empty) |
| `description` | `string-ascii 512` | Summary of the proposed policy change (non-empty) |
| `category` | `uint` | One of the five valid category constants (1-5) |
| `ipfs-hash` | `string-ascii 64` | IPFS CID pointing to the full policy document (non-empty) |
| `supersedes` | `(optional uint)` | `policy-id` of the existing policy this proposal replaces, or `none` |

---

#### `open-voting`

```
(open-voting (proposal-id uint)) -> (response bool uint)
```

Transitions a draft proposal to `STATUS-ACTIVE` and sets the voting window. The voting end block is calculated as `current-block + VOTING-PERIOD-BLOCKS` (1440 blocks, approximately 10 days). Only authorized callers may open voting.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the draft proposal to activate |

---

#### `cast-vote`

```
(cast-vote (proposal-id uint) (choice uint)) -> (response bool uint)
```

Records a vote on an active, open proposal. Only active employees may vote. Each employee may vote exactly once per proposal. The caller's configured vote weight is applied to the tally.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the active proposal to vote on |
| `choice` | `uint` | `1` for, `2` against, `3` abstain |

---

#### `finalize-proposal`

```
(finalize-proposal (proposal-id uint)) -> (response uint uint)
```

Evaluates the vote tally after the voting window has closed and sets the proposal status to either `STATUS-PASSED` or `STATUS-FAILED`. A proposal passes when both the quorum threshold (51% of eligible voter weight) and the approval threshold (60% of cast weight voted for) are satisfied. Returns the resulting status code. Only authorized callers may finalize.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the active proposal whose voting window has ended |

---

### Ratification

#### `ratify-proposal`

```
(ratify-proposal (proposal-id uint)) -> (response uint uint)
```

Converts a passed proposal into a canonical, ratified policy record and returns the new `policy-id`. If the proposal supersedes an existing policy, the old policy is marked inactive and an entry is appended to the amendment chain. The proposal status is updated to `STATUS-RATIFIED`. Only authorized callers may ratify.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of a passed proposal to ratify |

---

### Emergency Functions

#### `rescind-policy`

```
(rescind-policy (policy-id uint) (reason (string-ascii 256))) -> (response bool uint)
```

Immediately deactivates a ratified, active policy. A non-empty reason string is required for audit purposes. Only the contract owner may call this function.

| Parameter | Type | Description |
|---|---|---|
| `policy-id` | `uint` | ID of the active policy to rescind |
| `reason` | `string-ascii 256` | Mandatory explanation for the emergency rescission (non-empty) |

---

#### `cancel-proposal`

```
(cancel-proposal (proposal-id uint)) -> (response bool uint)
```

Sets a draft or active proposal to `STATUS-FAILED`, effectively cancelling it. Callable by any authorized administrator or by the original proposer. Cannot be called on proposals that have already been finalized, ratified, or previously failed.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the draft or active proposal to cancel |

---

### Read-Only Functions

#### `get-proposal`

```
(get-proposal (proposal-id uint)) -> (optional {...})
```

Returns the full proposal record for the given ID, or `none` if it does not exist.

---

#### `get-policy`

```
(get-policy (policy-id uint)) -> (optional {...})
```

Returns the full ratified policy record for the given ID, or `none` if it does not exist.

---

#### `get-employee`

```
(get-employee (employee principal)) -> (optional {...})
```

Returns the employee record for the given principal, or `none` if not enrolled.

---

#### `get-vote`

```
(get-vote (proposal-id uint) (voter principal)) -> (optional {...})
```

Returns the vote record cast by `voter` on the given proposal, or `none` if the voter has not voted.

---

#### `get-amendment`

```
(get-amendment (policy-id uint) (amendment-index uint)) -> (optional {...})
```

Returns a specific amendment history entry for a policy by its index.

---

#### `get-amendment-count`

```
(get-amendment-count (policy-id uint)) -> {count: uint}
```

Returns the total number of amendments recorded against a given policy. Returns `{count: u0}` if no amendments exist.

---

#### `get-total-employees`

```
(get-total-employees) -> uint
```

Returns the current count of active, enrolled employees used in quorum calculations.

---

#### `get-proposal-count`

```
(get-proposal-count) -> uint
```

Returns the total number of proposals ever submitted (the current nonce value).

---

#### `get-policy-count`

```
(get-policy-count) -> uint
```

Returns the total number of policies ever ratified (the current nonce value).

---

#### `is-contract-paused`

```
(is-contract-paused) -> bool
```

Returns `true` if the contract is currently paused.

---

#### `check-admin`

```
(check-admin (addr principal)) -> bool
```

Returns `true` if the given address holds administrator privileges.

---

#### `voting-active?`

```
(voting-active? (proposal-id uint)) -> bool
```

Returns `true` if the proposal is in `STATUS-ACTIVE` and the current block height is at or before the voting end block.

---

#### `get-proposal-result`

```
(get-proposal-result (proposal-id uint)) -> (response {...} uint)
```

Returns a summary object for a proposal containing:

| Field | Type | Description |
|---|---|---|
| `status` | `uint` | Current status code |
| `votes-for` | `uint` | Total weighted votes in favor |
| `votes-against` | `uint` | Total weighted votes against |
| `votes-abstain` | `uint` | Total weighted abstentions |
| `total-weight-cast` | `uint` | Sum of all weighted votes cast |
| `quorum-met` | `bool` | Whether the 51% participation threshold was reached |
| `approval-met` | `bool` | Whether the 60% approval threshold was reached |

---

#### `get-blocks-remaining`

```
(get-blocks-remaining (proposal-id uint)) -> (response uint uint)
```

Returns the number of blocks remaining in the voting window for an active proposal. Returns `u0` if voting has ended but the proposal has not been finalized. Returns `ERR-VOTING-CLOSED` if the proposal is not in `STATUS-ACTIVE`.

---

## Error Codes

| Constant | Code | Description |
|---|---|---|
| `ERR-NOT-AUTHORIZED` | `u100` | Caller does not have the required role |
| `ERR-NOT-FOUND` | `u101` | The referenced record does not exist |
| `ERR-ALREADY-EXISTS` | `u102` | The record being created already exists |
| `ERR-INVALID-PARAM` | `u103` | A parameter failed validation |
| `ERR-VOTING-CLOSED` | `u104` | The voting window has ended or the proposal is not active |
| `ERR-VOTING-OPEN` | `u105` | The voting window is still open |
| `ERR-ALREADY-VOTED` | `u106` | The caller has already cast a vote on this proposal |
| `ERR-NOT-ELIGIBLE` | `u107` | The caller is not an active employee eligible to vote |
| `ERR-QUORUM-NOT-MET` | `u108` | Participation did not reach the minimum quorum |
| `ERR-ALREADY-RATIFIED` | `u109` | The proposal has already been ratified |
| `ERR-ALREADY-SUPERSEDED` | `u110` | The policy has already been superseded or is inactive |
| `ERR-SELF-ACTION` | `u111` | An action was attempted on the caller's own account where prohibited |

---

## Status Codes

| Constant | Value | Meaning |
|---|---|---|
| `STATUS-DRAFT` | `u0` | Proposal created, not yet open for voting |
| `STATUS-ACTIVE` | `u1` | Voting is open |
| `STATUS-PASSED` | `u2` | Voting closed and thresholds met |
| `STATUS-FAILED` | `u3` | Voting closed and thresholds not met, or proposal cancelled |
| `STATUS-RATIFIED` | `u4` | Proposal has been ratified into a canonical policy |
| `STATUS-SUPERSEDED` | `u5` | Reserved for future use in direct policy supersession flows |

---

## Policy Categories

| Constant | Value | Description |
|---|---|---|
| `CATEGORY-HANDBOOK` | `u1` | Employee handbook updates |
| `CATEGORY-CONDUCT` | `u2` | Code of conduct policies |
| `CATEGORY-SAFETY` | `u3` | Workplace safety standards |
| `CATEGORY-BENEFITS` | `u4` | Employee benefits policies |
| `CATEGORY-STANDARDS` | `u5` | Internal operational standards |

---

## Voting Parameters

These constants are defined at the top of the contract and should be reviewed before deployment:

| Constant | Value | Description |
|---|---|---|
| `VOTING-PERIOD-BLOCKS` | `u1440` | Duration of the voting window (~10 days at 10-minute block times) |
| `MIN-QUORUM-PERCENT` | `u51` | Minimum percentage of active employee vote weight that must participate |
| `MIN-APPROVAL-PERCENT` | `u60` | Minimum percentage of cast weight that must vote in favor for a proposal to pass |

---

## Installation

RuleMint uses [Clarinet](https://github.com/hirosystems/clarinet) for local development, testing, and deployment.

**Prerequisites**

- [Clarinet](https://github.com/hirosystems/clarinet#installation) v2.x or later
- [Node.js](https://nodejs.org/) v18 or later (for Clarinet's JavaScript testing toolchain)
- Git

**Steps**

1. Clone the repository:

```bash
git clone https://github.com/your-org/rulemint.git
cd rulemint
```

2. Verify Clarinet is installed:

```bash
clarinet --version
```

3. Check the project configuration in `Clarinet.toml`. The contract entry should resemble:

```toml
[contracts.rulemint]
path = "contracts/rulemint.clar"
clarity_version = 3
epoch = "3.1"
```

4. Validate the contract:

```bash
clarinet check
```

5. Run the test suite:

```bash
clarinet test
```

6. Launch an interactive console against a local devnet:

```bash
clarinet console
```

---

## Deployment

**Local devnet**

Start a local Stacks devnet with:

```bash
clarinet devnet start
```

Deploy the contract to the running devnet using Clarinet's deployment plan:

```bash
clarinet deployments apply --devnet
```

**Testnet**

1. Generate a deployment plan for testnet:

```bash
clarinet deployments generate --testnet
```

2. Review the generated plan in `deployments/default.testnet-plan.yaml` and confirm the deployer address and fee settings.

3. Apply the deployment:

```bash
clarinet deployments apply --testnet
```

You will need testnet STX in the deployer wallet. Obtain testnet STX from the [Stacks testnet faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

**Mainnet**

1. Generate a mainnet deployment plan:

```bash
clarinet deployments generate --mainnet
```

2. Review all parameters, especially the deployer address, nonce, and fee settings in the generated plan.

3. Apply the deployment (requires a funded mainnet wallet):

```bash
clarinet deployments apply --mainnet
```

After deployment, the deployer address is automatically registered as the contract owner and as the first administrator via the initialization block at the bottom of the contract.

---

## Usage Walkthrough

The following sequence illustrates a complete policy governance lifecycle using `clarinet console` or equivalent contract calls.

**1. Add an administrator**

```clarity
(contract-call? .rulemint add-admin 'ST1ADMINISTRATOR_ADDRESS)
```

**2. Enroll employees**

```clarity
(contract-call? .rulemint enroll-employee
  'ST1EMPLOYEE_ONE
  "Alice Smith"
  "Engineering"
  u2
)
```

**3. Submit a proposal**

```clarity
(contract-call? .rulemint submit-proposal
  "Remote Work Policy 2026"
  "Establishes guidelines for hybrid and fully remote work arrangements."
  u1
  "QmXoypizjW3WknFiJnKLwHCnL72vedxjQkDDP1mXWo6uco"
  none
)
```

**4. Open voting (admin)**

```clarity
(contract-call? .rulemint open-voting u0)
```

**5. Cast votes (employees)**

```clarity
;; Vote in favor
(contract-call? .rulemint cast-vote u0 u1)

;; Vote against
(contract-call? .rulemint cast-vote u0 u2)

;; Abstain
(contract-call? .rulemint cast-vote u0 u3)
```

**6. Check results before finalization**

```clarity
(contract-call? .rulemint get-proposal-result u0)
(contract-call? .rulemint get-blocks-remaining u0)
```

**7. Finalize the proposal (admin, after voting window closes)**

```clarity
(contract-call? .rulemint finalize-proposal u0)
```

**8. Ratify the proposal (admin, if passed)**

```clarity
(contract-call? .rulemint ratify-proposal u0)
```

**9. Read the ratified policy**

```clarity
(contract-call? .rulemint get-policy u0)
```

**10. Submit a superseding proposal**

```clarity
(contract-call? .rulemint submit-proposal
  "Remote Work Policy 2027"
  "Updated remote work guidelines reflecting organizational changes."
  u1
  "QmNewIpfsHashForUpdatedDocument"
  (some u0)
)
```

Ratifying this new proposal will automatically deactivate policy `u0` and record an amendment chain entry linking the two policies.