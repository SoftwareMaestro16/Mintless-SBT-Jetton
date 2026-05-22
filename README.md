# Mintless SBT Jetton

Tolk implementation of a mintless, non-transferable SBT-style Jetton for TON.
The public surface stays compatible with standard Jetton indexers:

- master `get_jetton_data()`
- master `get_wallet_address(owner)`
- wallet `get_wallet_data()`
- standard burn opcode `0x595f07bc`
- TEP-64 on-chain metadata

The transfer opcode is present but rejected on-chain. This makes balances useful
for reputation, points, access rights, attestations, loyalty, non-transferable
airdrops, and any system where a balance should belong only to the recipient.

## What It Solves

- Large distributions without sending one mint transaction per user.
- Repeatable airdrops: new Merkle roots can increase an existing user balance.
- SBT behavior: users cannot transfer balances to another owner.
- Owner-consented claims: a claim must be sent by the same address that receives
  the SBT balance.
- Burnable balances: users can destroy their own tokens.
- Explorer/wallet compatibility through standard Jetton getters and metadata.
- Mintless API compatibility through `mintless_merkle_dump_uri`,
  `custom_payload_api_uri`, and `transfer` `custom_payload`.
- Optional immutable mode: admin can be dropped permanently.

## What It Does Not Do

- It does not make balances transferable.
- It does not host Merkle trees or proofs. You need off-chain storage/API for
  allocation snapshots and proofs.
- It does not prevent an active admin from changing future roots or metadata.
  Use a multisig admin and drop admin when the distribution should become final.
- It does not bypass Jetton raw amount limits. Jetton amounts are stored in
  elementary units as `VarUInteger 16`.

## Decimals

TON token metadata follows TEP-64. The `decimals` field is a UTF-8 string
containing a number from `0` to `255`. If omitted, wallets commonly assume `9`.

Decimals affect display only. On-chain balances are raw integer elementary units:

```text
raw_amount = user_amount * 10^decimals
```

The scripts accept raw nanos/elementary units. The web client converts
human-readable amounts using the selected decimals and rejects values that exceed
the Jetton amount limit.

## Contract Layout

```text
jetton/
  contracts/
    MintlessSbtMinter.tolk   Jetton master, Merkle root, claims, admin
    MintlessSbtWallet.tolk   Non-transferable wallet, burn support
    messages.tolk            Standard and custom message bodies
    storage.tolk             Persistent storage and getter replies
    merkle.tolk              Leaf and proof verification helpers
    fees-management.tolk     0.01 TON claim/burn minimum checks
  tests/                     Acton tests
  wrappers/                  Generated Tolk wrappers
  scripts/                   Deploy and management scripts
  AUDIT.md                   Security review notes
```

## Fees And Defaults

- Master deploy value: `0.03 TON`
- Root update value: `0.02 TON`
- Claim/minimum mint value: `0.01 TON`
- Burn minimum value: `0.01 TON`

These values are defaults and minimum checks for this project. If network fees or
storage costs change, test on testnet before using mainnet.

## Command Runbook

Use these commands from the `jetton/` directory.

One-time setup:

```bash
acton init --stdlib-only
acton --version
acton doctor
```

Build, wrappers, tests, lint, and format:

```bash
acton build
acton run wrappers
acton test tests
acton check
acton fmt --check .
```

Coverage, gas baseline, traces, and mutation checks:

```bash
acton test tests --coverage --coverage-format text
acton test tests --snapshot build/gas-baseline.json
acton test tests --baseline-snapshot build/gas-baseline.json --fail-on-diff
acton test tests --save-test-trace build/traces
acton test tests --mutate --mutate-contract MintlessSbtMinter --mutation-levels critical,major
acton test tests --mutate --mutate-contract MintlessSbtWallet --mutation-levels critical,major
```

The included GitHub Actions workflow runs these checks automatically.

## Deploy To Testnet

Copy the environment template:

```bash
cp .env.example .env
```

Edit metadata and optional admin fields:

```text
JETTON_NAME=Mintless SBT Jetton
JETTON_SYMBOL=MSBT
JETTON_DECIMALS=9
JETTON_IMAGE=https://example.com/logo.png
JETTON_ADMIN=EQ...
```

Deploy through TON Connect:

```bash
acton run deploy --net testnet --tonconnect --explorer tonviewer
```

The script prints:

```text
MINTER_ADDRESS=...
```

Save it in `.env`.

Read deployed state:

```bash
MINTER_ADDRESS=EQ... acton run info --fork-net testnet
```

## Update Merkle Root

Set the new cumulative root and version:

```bash
MINTER_ADDRESS=EQ... \
MERKLE_ROOT=0x... \
MERKLE_VERSION=1 \
ROOT_UPDATE_VALUE_NANOS=20000000 \
acton run update-root --net testnet --tonconnect --explorer tonviewer
```

Leaves are hashed as:

```text
hash("MSBT" tag, minter_address, merkle_version, owner_address, cumulative_amount)
```

The tree stores cumulative amounts. If a user already claimed `100` and the next
root gives them `150`, the next claim mints only `50`.

## Verify Merkle Data

The contract stores only `merkleRoot`, `merkleVersion`, and optional
`merkleContent`. The full tree and per-user proofs live off-chain.

Check the on-chain root:

```bash
MINTER_ADDRESS=EQ... acton run info --fork-net testnet
```

Verify one proof against the current deployed root:

```bash
MINTER_ADDRESS=EQ... \
OWNER_ADDRESS=EQ... \
CUMULATIVE_AMOUNT_NANOS=150000000000 \
PROOF_CELL_BOC=te6... \
acton run verify-proof --fork-net testnet
```

For production, also recompute the root from the published allocation snapshot
and compare it with `get_mintless_data().merkleRoot` before signing
`update-root`.

## Merkle Limits And Cost Model

The full Merkle tree is not stored on-chain. The master stores one `uint256`
root, one version, optional metadata/content, admin, and total supply. The
already claimed cumulative amount is stored in each holder's Jetton wallet, not
in the master.

Per operation cost:

- root update: O(1), cheap, because it stores only the new root/version/content;
- claim: O(log N), because the proof has one sibling hash per tree level;
- first claim for an address also deploys that user's Jetton wallet, which then
  stores `claimedCumulative`;
- burn: O(1), wallet balance update plus master supply notification.

Current TON limits that matter for proofs:

- one cell stores up to `1023` bits and up to `4` refs;
- message limit is `8192` cells or `2^21` bits;
- cell depth limit in messages/account state is `512`.

This project's proof format is a linked path with one cell per Merkle level.
That makes the theoretical proof depth limit `512`, while practical production
limits should be much lower and measured with `acton test --snapshot`. For a
balanced binary tree, proof depth is `ceil(log2(number_of_leaves))`: 1 million
leaves need about 20 proof nodes, 1 billion leaves need about 30 proof nodes.

Holder count has two separate limits:

- Off-chain allocation tree: practically very large. A balanced tree with depth
  `32` already covers about `4.29B` leaves.
- On-chain claim state: distributed across per-user Jetton wallets. The master
  does not grow with holder count. Each claimant pays/receives the cost of their
  own wallet deployment and storage.

The safest production process is to set a target holder count, generate a
snapshot with that many leaves, run gas/state benchmarks, and only then freeze
the root update plan.

## Claim

Claims use raw elementary units:

```bash
MINTER_ADDRESS=EQ... \
OWNER_ADDRESS=EQ... \
CUMULATIVE_AMOUNT_NANOS=150000000000 \
PROOF_CELL_BOC=te6... \
CLAIM_VALUE_NANOS=10000000 \
acton run claim --net testnet --tonconnect --explorer tonviewer
```

`OWNER_ADDRESS` must match the sender wallet address. Third-party claims are
rejected so a user cannot be forced to receive an SBT balance by another wallet.

## Mintless API And Custom Payload

The contract exposes the metadata keys used by mintless tooling:

- `mintless_merkle_dump_uri`: immutable/static dump of the published allocation
  tree or proof dataset;
- `custom_payload_api_uri`: API base URL that can return a claim payload for a
  given owner.

The on-chain wallet accepts the standard Jetton transfer body
`transfer#0f8a7ea5` only when it is a self-claim:

```text
destination = owner_address
response_destination = owner_address or null
amount = cumulative_amount
forward_ton_amount = 0
custom_payload = merkle_airdrop_claim#0df602d6 proof:^Cell
```

That `custom_payload` is:

```text
merkle_airdrop_claim#0df602d6 proof:^Cell = CustomPayload;
```

In this project `proof` is the linked proof path used by `merkle.tolk`, not the
full off-chain allocation dump. The wallet verifies owner intent and forwards a
trusted claim to the master; the master verifies the proof against the current
root/version; the wallet then mints only the cumulative delta.

Important compatibility note: this is a Jetton-compatible SBT contract with a
mintless-compatible `custom_payload` opcode, but it is not a byte-for-byte
implementation of the reference TEP-177 exotic MerkleProof/HashMap proof
layout. For automatic Tonkeeper/TonAPI mintless support, either your
`custom_payload_api_uri` must serve this project's exact linked proof format and
be accepted by the integration partner, or the contracts must be migrated to the
reference proof layout and tested on testnet first.

Normal transfers remain disabled: a transfer without this payload, to another
recipient, with a non-zero `forward_ton_amount`, or from a non-owner sender is
rejected. If a wallet is not deployed yet, a custom-payload API should return
the wallet `StateInit` together with the transfer payload, or the user can use
the direct master `ClaimMintless` path shown above.

Minimal API response shape for external services:

```json
{
  "owner": "EQ...",
  "jetton_wallet": "EQ...",
  "cumulative_amount": "150000000000",
  "custom_payload": "base64-boc-of-merkle_airdrop_claim",
  "state_init": "optional-base64-boc-for-first-wallet-deploy"
}
```

Explorers and wallets can show the on-chain part through `get_jetton_data`,
`get_wallet_address`, `get_wallet_data`, and `get_mintless_data`. They cannot
derive individual proofs from the contract alone; they must read the published
dump/API and compare its root with `get_mintless_data().merkleRoot`.

## Burn

```bash
MINTER_ADDRESS=EQ... \
BURN_AMOUNT_NANOS=1000000000 \
BURN_VALUE_NANOS=10000000 \
acton run burn --net testnet --tonconnect --explorer tonviewer
```

Burning reduces wallet balance and total supply, but does not reduce the claimed
cumulative amount. Old proofs cannot re-mint burned tokens.

## Admin Operations

Change metadata from environment fields:

```bash
acton run change-metadata --net testnet --tonconnect --explorer tonviewer
```

Change or remove admin:

```bash
NEW_ADMIN_ADDRESS=EQ... acton run change-admin --net testnet --tonconnect
NEW_ADMIN_ADDRESS= acton run change-admin --net testnet --tonconnect
```

When admin is `null`, no one can update roots, metadata, or admin again.

## Docs Used

- TON Jetton API: `get_jetton_data`, `get_wallet_data`, burn/transfer layouts
- TON token metadata / TEP-64: on-chain metadata, `decimals` range `0..255`
- TON mintless Jetton docs: Merkle roots, off-chain proof infrastructure
- `ton-community/mintless-jetton`: reference TEP-177 proof/API implementation
- TON deploy message docs: `StateInit` deployment model
