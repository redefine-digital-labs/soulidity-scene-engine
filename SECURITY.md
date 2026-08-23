# Security

## Status

Infinite Flow Engine P0 passes strict local compilation, Move unit tests, release-verifier tests, and SDK tests. It has not received an independent third-party security audit. Do not place high-value assets or configure high losses or rewards in an unaudited deployment.

The checked-in production release gate is intentionally blocked by unresolved dependency, provenance, and mainnet dry-run evidence. See [DEPLOYMENT.md](DEPLOYMENT.md).

## Core invariants

1. Each Soul has at most one Profile, and each Profile has at most one active Run.
2. A Run can finalize or abort only once.
3. Receipt, Outcome, Injury, and bound Item objects are frozen after creation.
4. SceneVersion, rule package, template, Profile, Vault, and Treasury identities are pinned by the Run.
5. A new Run atomically reserves `max_reward`; concurrent Runs cannot oversell a Vault.
6. Finalize pays from the reserve and returns unused funds; abort returns the entire reserve.
7. Asset loss comes only from the entry escrow.
8. Abort before a committed draw does not deduct escrow; abort after a committed draw deducts only the approved `abandon_loss`.
9. Outcomes are bounded by entry policy, SceneVersion, the display-score hard cap, and the seven-day Injury cap.
10. An old owner cannot act after the Soul ownership epoch changes.
11. Ownership abort does not write Outcome, attributes, Injury, or failure counters; it creates only a factual Receipt.
12. Pause blocks new Runs but cannot block an active Run.
13. After a committed draw, a keeper may perform deterministic settlement but cannot choose a route, submit an action, or draw.
14. Every input, capacity, and arithmetic check that can abort completes before random generation.
15. The post-draw engine path contains no result branch, HP/resource update, assertion, dynamic lookup, object creation, or external callback.
16. The draw transaction digest is committed on-chain; the same transaction cannot read or apply the result.
17. A draw refreshes the full settlement timeout, so a draw one millisecond before the old deadline is not immediately slashable.
18. SceneVersion timeouts and individual Injuries are capped at seven days.
19. Treasury withdrawal requires the creator and matching capability and pays only the pinned recipient.
20. `create_profile` atomically creates and shares the Profile; a caller cannot register and retain it in an address or wrapper.

Regression coverage in `sources/runtime_tests.move` includes:

- same-transaction random read/settlement rejection and double-settlement rejection;
- timeout and ownership change before and after a committed draw;
- keeper progression, pause after draw, and near-deadline refresh;
- replacement SceneVersion, Vault, and Treasury attempts;
- Profile active-slot and Vault reserve concurrency;
- seven-day timeout/Injury limits and the display-score hard cap;
- recovery from an immutable Injury after Soul transfer.

## Reward reserve and abandonment loss

Vault accounting follows:

```text
available + outstanding reserve + paid = funded
```

A production reconciler should compare `RewardReserved`, `RewardReservationReleased`, and current object state. Finalize and abort require the exact Vault and Treasury recorded in the Run; replacement objects under the same Scene Root fail.

`abandon_loss` is frozen at entry and cannot exceed `max_asset_loss`. The permanent `has_committed_draw` flag prevents a player from seeing a result, continuing until the roll is cleared, and then escaping the approved penalty. Receipt and event data record actual loss. A committed timeout increments `committed_abandons`; an ownership change does not count as player abandonment.

## Capabilities, pause, and keepers

A shared `SceneTemplateCap<T>` is not complete rule authority. Every template path also requires the witness `T`, which only the rule module may construct. Never expose a public witness constructor.

`assert_template_cap` applies to publication and new Runs and enforces pause. Active Runs use `assert_template_identity`, preventing an administrator from using pause to trap escrow or force abandonment loss.

Keeper APIs open only after a random result is committed and the transaction digest changes. They omit the sender check but still require the live Soul owner and epoch. A template's keeper facade must freeze Outcome and event parameters rather than exposing arbitrary deltas to the caller.

## Randomness review requirements

Any change to `resolve_random_turn` must preserve the validation barrier:

- validate inputs, phase, deadline, event capacity, and overflow-prone arithmetic before creating the generator;
- lock the threshold, failure HP, and success resource before the draw;
- compute the settlement deadline before the draw and only assign it afterward;
- after the draw, forbid success branching, HP/resource changes, callbacks, dynamic fields, object creation, and result-dependent aborts;
- make the draw the template facade's final rule call;
- settle exactly once in a later transaction;
- reject reading, opening, continuing, or finalizing before settlement;
- add tests for unchanged transaction-A state, one-shot transaction-B application, same-transaction rejection, and retry rejection.

The engine can prove only its own path. An external facade still holds `&Random` after the call, so template review must confirm that it neither draws again nor appends fallible work. Wallets must not place draw and settlement in the same PTB.

## Profile and namespaces

`Profile.attribute_score` is a display total capped at 1,000,000,000. Any permissionless Scene can affect it with player authorization. It must never control:

- cross-Scene admission;
- rewards or collateral value;
- economic discounts, governance power, or rarity proofs.

Trusted progression reads the on-chain stream for an approved `AcceptedOutcome.namespace`. P0 has no bounded namespace ledger. Clients should prominently display deadline, maximum loss, abandonment loss, and reserved reward before entry.

Because a permissionless Scene can occupy `active_run_id` until timeout, SceneVersion timeouts are capped at seven days.

## Items and Injury

A bound Item is an immutable Soul-bound badge, not an address-owned NFT with disabled transfer. Rules must validate its Soul ID, source Receipt, and source SceneVersion. Only unbound Items transfer to an address. P0 `durability` is immutable and does not imply a mutable equipment system.

An Injury is also immutable. `recover_injury` borrows `&Injury` and clears only the Profile pointer. The fact does not become trapped in the old wallet after a Soul transfer and is not destroyed during recovery.

## Shared objects and Profile creation

A `share_*` function can only share an object created in the same PTB. Prefer atomic facades. `runtime::new_profile` is package-only; wallets use `create_profile`, which registers and shares the Profile atomically.

## External game lifecycle

The engine's two permissionless abort paths may bypass state owned by an external game package. A game must not treat its own session object as the sole lifecycle authority. It should:

- read the engine Run phase and finalized flag;
- consume `RunAborted` and frozen Receipt facts for reconciliation;
- clean up game-side sessions idempotently;
- avoid locking a Soul, Profile, or asset when game-side state is stale.

## Release, UpgradeCap, and dependencies

A production release accepts only one atomic PTB:

```text
publish package -> UpgradeCap
0x2::package::make_immutable(UpgradeCap)
```

An original package ID stabilizes type identity but does not freeze bytecode. Effects and publisher-owned-object inventory must prove that publication left no UpgradeCap before a production SceneVersion is created.

The execution gate also requires two distinct read-only artifacts created within 24 hours:

- a successful `--dry-run --json` of the same atomic publish PTB, not a preview;
- successful `verify-source --verify-deps --json` against the target on-chain Soulidity package.

Both artifacts bind the network, chain ID, clean Infinite Flow Engine commit, and `Move.lock`. Source-verification evidence also binds an exact upstream commit, vendor-tree hash, and package ID. The current `SOURCE_REVISION` is a local snapshot and cannot satisfy this rule.

Vendoring Soulidity makes the local compile input reproducible, but the recorded mainnet and testnet Soulidity UpgradeCaps were address-owned under a compatible policy as of 2026-07-31. An immutable engine still trusts that upstream governance. Every release must re-check dependency IDs, source, UpgradeCap owner, policy, version, digest, and package binding.

## Known P0 limitations

- solo play only; Party, commit-reveal, and SceneSessionCap are not implemented;
- SUI-only RewardVault;
- basis points are frozen metadata, not automatic fee splitting;
- no market runtime lock;
- rolling hash is not a Merkle inclusion proof;
- no mutable durability or SoulInventory;
- no namespace ledger, anti-Sybil system, or jurisdiction controls;
- the raw Soul test adapter exists only under `#[test_only]`; production reads the real SoulState.

## Reporting a vulnerability

Use [GitHub private vulnerability reporting](https://github.com/redefine-digital-labs/infinite-flow-engine/security/advisories/new). Do not open a public issue for an undisclosed vulnerability.

Include the affected function, object pre-state, reproducible PTB, Move abort code, and whether the issue involves assets, randomness, exit availability, or keeper progress. Only the current `main` branch is considered on a best-effort, pre-release basis; there is no supported production deployment or response-time SLA during P0. Coordinate disclosure through the private advisory.
