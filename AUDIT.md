# Mintless SBT Jetton Audit Notes

Date: 2026-05-21

Scope:

- `MintlessSbtMinter.tolk`
- `MintlessSbtWallet.tolk`
- `messages.tolk`
- `storage.tolk`
- `merkle.tolk`
- `jetton-utils.tolk`
- `fees-management.tolk`
- `tests/*`

References checked:

- TON Jetton API / TEP-74 message and getter surface
- TON token metadata / TEP-64 on-chain metadata and `decimals`
- TON mintless Jetton documentation
- TON deployment / `StateInit` documentation

## Summary

No critical or high-severity issues are open after this pass.

The implementation is intentionally not a transferable mintless Jetton. It is a
non-transferable SBT Jetton that keeps standard Jetton getters for indexing while
rejecting transfers in wallet logic.

## Security Properties

### Mint Authorization

Minting happens only through `ClaimMintless` on the master. The master verifies:

- owner is in basechain workchain;
- message sender is either the same address as `ownerAddress` or the
  deterministic Jetton wallet for that owner/master pair;
- current Merkle version is non-zero;
- Merkle proof matches `(minter, version, owner, cumulativeAmount)`.

The master then sends the verified cumulative amount to the deterministic Jetton
wallet. The wallet verifies that `cumulativeAmount > claimedCumulative`, mints
only the delta, stores the new `claimedCumulative`, and notifies the master to
increase `totalSupply`.

### Replay Protection

Each wallet stores `claimedCumulative`. Reusing the same proof reaches the
wallet but fails there with `Errors.NothingToClaim`. This keeps master state
O(1) while claim state is distributed across holder wallets.

### Burn Safety

Burn is owner-only in the wallet and the master validates that the notification
sender is the deterministic wallet for `burnInitiator`. Burn decreases
`totalSupply` but does not reduce wallet `claimedCumulative`, so old proofs
cannot restore burned tokens.

### Transfer Lock

`AskToTransfer` without a mintless claim `custom_payload` always throws
`Errors.TransferDisabled`.

`AskToTransfer` with `merkle_airdrop_claim#0df602d6` is accepted only as a
self-claim: sender must be the wallet owner, destination must be the same owner,
optional excess destination must be the same owner or null, and
`forwardTonAmount` must be zero. It does not transfer balance to another owner;
it forwards a trusted `ClaimMintless` request to the master.

`InternalTransferStep` is accepted only from the minter and only when
`transferInitiator == null`. Peer wallet transfers cannot credit balances.

### Merkle Domain Separation

Leaves include:

- fixed tag `0x4d534254`;
- minter address;
- Merkle version;
- owner address;
- cumulative amount.

This prevents proof reuse across minters and versions.

Proof cells are parsed as a single linked path. Each proof node must contain
exactly the sibling hash, one direction bit, and at most one next reference.

### Bounce Recovery

Claim notification messages from wallet to master use rich bounce. If the
notification bounces, the wallet restores its previous balance and
`claimedCumulative`. Wallet burn bounces are accepted only from the minter.

### Admin Controls

Only `adminAddress` can:

- update Merkle root;
- change metadata;
- change or remove admin.

When admin is set to `null`, admin actions become permanently unavailable.

## Tests

The Acton tests cover:

- successful claim and wallet deployment;
- duplicate claim rejection;
- cumulative root update minting only the delta;
- standard transfer `custom_payload` claim path;
- strict self-claim checks for `custom_payload` sender, destination,
  response destination, and `forward_ton_amount`;
- invalid proof rejection;
- malformed proof rejection;
- old-root proof replay rejection after a version update;
- zero cumulative amount rejection;
- claim below `0.01 TON` rejection;
- owner-only claim;
- forged claim notification rejection;
- transfer rejection;
- forged internal-transfer credit rejection;
- owner-only burn;
- zero burn rejection;
- burn below `0.01 TON` rejection;
- forged burn notification rejection;
- master total-supply underflow guard;
- forged burn bounce rejection;
- burn does not reopen old entitlement;
- non-admin rejection;
- admin change;
- admin removal;
- rich bounce restoration;
- forged rich bounce rejection.

## Residual Risks

### Off-chain Tree Infrastructure

The contract verifies only the proof/root relationship. The off-chain tree
builder, proof API, CDN, and allocation source are out of scope and must be
audited separately.

Mitigation: publish immutable Merkle snapshots, include `mintless_merkle_dump_uri`
and `custom_payload_api_uri` metadata, and test proofs against contract hashing
before updating root.

### Mintless API Compatibility

The contract supports the standard `transfer#0f8a7ea5` carrier and
`merkle_airdrop_claim#0df602d6 proof:^Cell` custom-payload opcode used by
mintless tooling. The proof payload format is this project's cumulative linked
Merkle path, so external APIs must produce exactly that cell and include wallet
`StateInit` for first-wallet claims if they want wallets to claim through the
Jetton wallet route.

This is not a drop-in implementation of the reference TEP-177 wallet-side
MerkleProof/HashMap proof format. Native wallet automation such as Tonkeeper's
mintless indexing may require a project-specific `custom_payload_api_uri`
integration or a migration to the reference proof layout before launch.

Mitigation: publish API documentation and golden test vectors for
`custom_payload`, proof cell BOC, wallet address, and expected root before
requesting wallet/indexer support. If automatic Tonkeeper/TonAPI mintless
recognition is mandatory, test against their mintless tooling on testnet before
mainnet deployment.

### Admin Trust

An active admin can change future roots and metadata.

Mitigation: use a multisig admin and call admin removal after finalizing the
distribution.

### Storage Growth

The master no longer stores one claimed entry per owner. Claim state is
distributed into holder wallets, so master storage does not grow with holder
count. Total system storage still grows by one wallet per claiming holder.

Mitigation: benchmark wallet deployment and storage rent at the target holder
count and keep enough value attached to first-claim transactions.

### Fee Drift

Claim/burn minimum is fixed to `0.01 TON`. Network fees and storage prices may
change.

Mitigation: run testnet and fork tests before mainnet launches. Increase the
client attached value if wallet deployment bounces.

### Decimals

TEP-64 allows `decimals` from `0` to `255`, but Jetton raw amounts are bounded by
`VarUInteger 16`.

Mitigation: clients must convert display amounts to raw units and reject raw
values above the Jetton amount limit. The included web client and deploy scripts
validate the `0..255` range, but arbitrary metadata cells sent directly by an
admin should still be reviewed before signing.
