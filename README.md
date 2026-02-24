# RecycleProof

A SIP-010 fungible token contract on the Stacks blockchain that mints tokens representing recycled plastic inputs. Each token represents a verified kilogram of recycled plastic, providing immutable on-chain tracking metrics for circular economy accountability.

---

## Overview

RecycleProof (ticker: **RCP**) allows approved recyclers to submit batch records of plastic waste they have processed. Upon submission, RCP tokens are minted proportional to the weight of plastic recycled. Admins verify batches on-chain, and token holders can burn their tokens to retire offsets and record environmental claims.

- **Token:** RecycleProof
- **Symbol:** RCP
- **Decimals:** 6
- **Tokens per kg recycled:** 1,000,000 (1 RCP = 1 kg at base precision)
- **Standard:** SIP-010 Fungible Token

---

## Features

- **Permissioned minting** — Only admin-approved recyclers can submit batches and trigger token minting.
- **Batch tracking** — Every recycling event is recorded on-chain with plastic type, weight, location, facility ID, and submission block height.
- **Plastic type classification** — Supports seven standard plastic resin codes (PET, HDPE, PVC, LDPE, PP, PS, Other).
- **Batch verification** — Admins can close and verify submitted batches, stamping them with a verifier principal and block height.
- **Platform fee** — A configurable basis-point fee (default 0.50%, max 10%) is collected on each mint and directed to a fee recipient.
- **Token retirement** — Token holders can burn RCP tokens with a stated reason, creating an immutable offset retirement record.
- **Per-type metrics** — Cumulative kg, batch count, and tokens issued are tracked for each plastic type.
- **Role management** — A two-tier permission system with a contract owner and multiple admins.
- **Mint pause** — The contract owner can pause all minting activity.
- **Mint preview** — A read-only function computes expected token amounts and fees before submission.

---

## Contract Functions

### SIP-010 Standard

#### `get-name`
Returns the token name.
- **Params:** none
- **Returns:** `(ok "RecycleProof")`

#### `get-symbol`
Returns the token ticker symbol.
- **Params:** none
- **Returns:** `(ok "RCP")`

#### `get-decimals`
Returns the number of decimal places.
- **Params:** none
- **Returns:** `(ok u6)`

#### `get-balance`
Returns the RCP balance of an account.
- **Params:** `account` — principal to query
- **Returns:** `(ok uint)`

#### `get-total-supply`
Returns the total number of RCP tokens minted.
- **Params:** none
- **Returns:** `(ok uint)`

#### `get-token-uri`
Returns the optional metadata URI for the token.
- **Params:** none
- **Returns:** `(ok (optional (string-utf8 256)))`

#### `transfer`
Transfers RCP tokens from sender to recipient. The caller must be the sender.
- **Params:**
  - `amount` — token amount (uint, must be > 0)
  - `sender` — sending principal
  - `recipient` — receiving principal
  - `memo` — optional 34-byte buffer
- **Returns:** `(ok true)` or error

---

### Admin Management

#### `add-admin`
Grants admin privileges to a principal. Only the contract owner may call this.
- **Params:** `new-admin` — principal to promote
- **Returns:** `(ok true)` or `ERR-NOT-AUTHORIZED` / `ERR-ALREADY-EXISTS`

#### `remove-admin`
Revokes admin privileges from a principal. Only the contract owner may call this.
- **Params:** `admin` — principal to demote
- **Returns:** `(ok true)` or `ERR-NOT-AUTHORIZED` / `ERR-NOT-FOUND`

---

### Recycler Management

#### `approve-recycler`
Registers a recycler and marks them active. Callable by any admin.
- **Params:**
  - `recycler` — principal to approve
  - `name` — display name for the recycler (string-ascii 64, non-empty)
- **Returns:** `(ok true)` or error

#### `revoke-recycler`
Sets a recycler's active flag to false, preventing future batch submissions.
- **Params:** `recycler` — principal to revoke
- **Returns:** `(ok true)` or `ERR-NOT-AUTHORIZED` / `ERR-NOT-FOUND`

---

### Batch Submission and Minting

#### `submit-batch`
Records a recycling event and mints RCP tokens to the caller. The caller must be an approved, active recycler and minting must not be paused. Net tokens (after fee) go to the recycler; fee tokens go to the fee recipient.
- **Params:**
  - `plastic-type` — resin code uint (1–7)
  - `kg-amount` — kilograms recycled (uint, 1–100,000)
  - `location` — geographic or descriptive location (string-ascii 128, non-empty)
  - `facility-id` — processing facility identifier (string-ascii 32, non-empty)
  - `notes` — free-form notes (string-ascii 256)
- **Returns:** `(ok batch-id)` or error

**Plastic type codes:**

| Code | Type |
|------|------|
| u1 | PET — Polyethylene terephthalate |
| u2 | HDPE — High-density polyethylene |
| u3 | PVC — Polyvinyl chloride |
| u4 | LDPE — Low-density polyethylene |
| u5 | PP — Polypropylene |
| u6 | PS — Polystyrene |
| u7 | Other / mixed |

---

### Batch Verification

#### `verify-batch`
Closes a batch and records the verifying admin and block height. Callable by any admin. A batch may only be verified once.
- **Params:** `batch-id` — uint identifier of the batch to verify
- **Returns:** `(ok true)` or `ERR-NOT-AUTHORIZED` / `ERR-NOT-FOUND` / `ERR-BATCH-ALREADY-CLOSED`

---

### Token Burning

#### `burn-tokens`
Burns RCP tokens from the caller's balance and creates an immutable retirement record.
- **Params:**
  - `amount` — number of tokens to burn (uint, must be > 0)
  - `reason` — retirement rationale (string-ascii 128)
- **Returns:** `(ok burn-id)` or `ERR-INVALID-AMOUNT` / `ERR-INSUFFICIENT-BALANCE`

---

### Platform Configuration (Owner Only)

#### `set-fee-bps`
Updates the platform mint fee in basis points. Maximum allowed value is 1000 (10%).
- **Params:** `new-bps` — uint fee in basis points
- **Returns:** `(ok true)` or error

#### `set-fee-recipient`
Changes the address that receives platform fee tokens.
- **Params:** `new-recipient` — principal
- **Returns:** `(ok true)` or error

#### `set-token-uri`
Updates the metadata URI for the token.
- **Params:** `new-uri` — optional UTF-8 string (up to 256 chars)
- **Returns:** `(ok true)` or error

#### `set-minting-paused`
Pauses or resumes batch submission and minting.
- **Params:** `paused` — bool
- **Returns:** `(ok true)` or error

---

### Read-Only Queries

#### `get-batch`
Returns the full record for a batch.
- **Params:** `batch-id` — uint
- **Returns:** optional batch struct

#### `get-recycler-info`
Returns the registration record for a recycler.
- **Params:** `recycler` — principal
- **Returns:** optional recycler struct

#### `get-recycler-batches`
Returns the list of batch IDs submitted by a recycler (capped at 100).
- **Params:** `recycler` — principal
- **Returns:** `(list 100 uint)`

#### `get-plastic-metrics-by-type`
Returns cumulative kg, batch count, and tokens issued for a plastic type.
- **Params:** `plastic-type` — uint (1–7)
- **Returns:** `{ total-kg, batch-count, tokens-issued }`

#### `get-burn-record`
Returns the retirement record for a burn event.
- **Params:** `burn-id` — uint
- **Returns:** optional burn struct

#### `get-platform-stats`
Returns a snapshot of global contract state including total supply, total burned, total kg recycled, batch count, fee configuration, pause status, and current block height.
- **Params:** none
- **Returns:** stats struct

#### `get-circulating-supply`
Returns total supply minus total burned tokens.
- **Params:** none
- **Returns:** uint

#### `is-recycler-approved`
Returns true if the given principal is an active approved recycler.
- **Params:** `who` — principal
- **Returns:** bool

#### `is-admin-check`
Returns true if the given principal is the contract owner or an admin.
- **Params:** `who` — principal
- **Returns:** bool

#### `preview-mint`
Calculates expected token amounts and fee for a given kg input without submitting a batch.
- **Params:** `kg-amount` — uint
- **Returns:** `{ kg-amount, tokens-raw, fee-tokens, tokens-net, fee-bps }`

---

## Error Codes

| Constant | Code | Description |
|----------|------|-------------|
| `ERR-NOT-AUTHORIZED` | u100 | Caller lacks required permissions |
| `ERR-NOT-FOUND` | u101 | Requested record does not exist |
| `ERR-ALREADY-EXISTS` | u102 | Record already exists |
| `ERR-INVALID-AMOUNT` | u103 | Amount is zero or exceeds maximum |
| `ERR-INVALID-PARAMS` | u104 | A parameter value is invalid or empty |
| `ERR-RECYCLER-NOT-APPROVED` | u105 | Caller is not an approved active recycler |
| `ERR-BATCH-ALREADY-CLOSED` | u106 | Batch has already been verified and closed |
| `ERR-BATCH-NOT-CLOSED` | u107 | Batch has not yet been closed |
| `ERR-TRANSFER-FAILED` | u108 | Token transfer operation failed |
| `ERR-INSUFFICIENT-BALANCE` | u109 | Caller does not have enough tokens |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.x or later
- [Node.js](https://nodejs.org/) 18+ (for Clarinet toolchain)
- Git

### Install Clarinet

```bash
# macOS via Homebrew
brew install clarinet

# Or via cargo
cargo install clarinet
```

### Clone and Set Up the Project

```bash
git clone https://github.com/your-org/recycle-proof.git
cd recycle-proof
```

### Initialize Clarinet Project (if starting fresh)

```bash
clarinet new recycle-proof
cd recycle-proof
```

Place the contract file at `contracts/recycle-proof.clar`.

Register the contract in `Clarinet.toml`:

```toml
[contracts.recycle-proof]
path = "contracts/recycle-proof.clar"
clarity_version = 3
epoch = "3.0"
```

### Check the Contract

```bash
clarinet check
```

### Run Tests

```bash
clarinet test
```

### Open the REPL

```bash
clarinet console
```

---

## Deployment

### Testnet Deployment

1. Ensure you have a funded Stacks testnet wallet. You can request testnet STX from the [Stacks faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

2. Set your deployer account in `settings/Devnet.toml` or use the Hiro Platform.

3. Deploy using the Stacks CLI:

```bash
stx deploy_contract recycle-proof contracts/recycle-proof.clar \
  --testnet \
  --fee 2000 \
  --nonce <your-nonce> \
  -t https://api.testnet.hiro.so \
  -k <your-private-key>
```

Or deploy via Clarinet and the Hiro Platform:

```bash
clarinet deployments generate --testnet
clarinet deployments apply -p deployments/testnet.devnet-plan.yaml
```

4. After deployment, confirm the contract is live on the [Stacks Testnet Explorer](https://explorer.hiro.so/?chain=testnet).

### Mainnet Deployment

1. Fund your deployer wallet with sufficient STX to cover transaction fees.

2. Generate and review the mainnet deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Apply the deployment:

```bash
clarinet deployments apply -p deployments/mainnet.devnet-plan.yaml
```

4. Verify the deployed contract on the [Stacks Explorer](https://explorer.hiro.so/).

### Post-Deployment Setup

After deployment, perform the following initialization steps using the contract owner wallet:

1. **Optionally update the token URI** to point to your hosted metadata:
   ```
   (contract-call? .recycle-proof set-token-uri (some u"https://your-domain.com/metadata"))
   ```

2. **Add admins** who will approve recyclers and verify batches:
   ```
   (contract-call? .recycle-proof add-admin 'SP...)
   ```

3. **Approve recyclers** with their organization names:
   ```
   (contract-call? .recycle-proof approve-recycler 'SP... "Acme Recycling Co")
   ```

4. **Optionally adjust the platform fee** (default is 50 bps / 0.50%):
   ```
   (contract-call? .recycle-proof set-fee-bps u25)
   ```

---

## License

MIT