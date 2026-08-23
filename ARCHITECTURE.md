# Infinite Flow Engine Architecture

## 1. Trust boundary

Infinite Flow Engine provides the shared safety model. External template packages define game-specific rules.

```text
Soulidity SoulState
  current_owner + ownership_epoch
              |
              v
Infinite Flow Engine -------- frozen SceneVersion
  Profile / Run / Escrow       rule package + template type
  Reserve / Receipt / Outcome  limits + hashes + namespace
              |
              v
External Template Package
  private witness T
  wallet-facing facade
  deterministic rule table
```

Backends and indexers have no authority to sign outcomes. Objects and events are sufficient to verify lifecycle, settlement, final state, and rolling commitments. Exact action replay also requires transaction inputs or commitment preimages retained by the template or indexer. A private template witness prevents callers from bypassing rule parameters, but each template package still requires an independent code review.

## 2. Scene supply and pause semantics

`SceneRegistry` stores the version-discovery index and the unique Soul-to-Profile mapping. `SceneRoot` is the stable Scene identity. A frozen `SceneVersion` pins:

- witness original package, template ID, and rule version;
- manifest/content hashes and minimum runtime/visual levels;
- turn, timeout, event, damage, item, and Injury limits;
- entry fee, maximum loss/reward, Outcome schema, namespace, and reserved basis points.

Registry, Scene, and template pause flags are entry gates. They block publication or new Runs but do not block settlement of an existing Run. Active Runs use `assert_template_identity` rather than a pause-aware capability check, so a creator cannot trap player escrow after entry.

Run creation enforces `min_runtime_version <= runtime::VERSION` and requires the avatar's `visual_mode` to satisfy `min_visual_level`. A template must simulate its shortest valid path before publication and choose a `max_events` capacity that can hold every mandatory event.

## 3. Soul continuity

`SceneRegistry` permits at most one `SoulPlayProfile` per Soul ID. The Profile records:

- creation and latest ownership epochs;
- completed, failed, aborted, and committed-abandonment counts;
- one `active_run_id`;
- latest Receipt/Outcome and current Injury IDs;
- a capped global display score.

The Profile stores no history vector. Frozen Receipts, Outcomes, and events carry history. `new_solo_run` atomically claims the active slot. Finalize and both abort paths must match that Run before clearing it.

After an ownership-epoch change, the old owner cannot act. An ownership abort creates a factual Receipt and updates `aborted_runs` and `latest_receipt_id`, but it does not create an AcceptedOutcome or modify attributes, Injury, or the failed counter.

`attribute_score` is an untrusted display aggregate because permissionless Scenes can affect it. Trusted progression must aggregate `AcceptedOutcome` facts within an approved namespace. A bounded namespace ledger remains future work.

## 4. Pinned Run, version, and economy objects

Each `SoloRun` is an independent shared object. Creation pins:

- Scene Root, SceneVersion, rule package, and template ID;
- Soul, Profile, owner, and ownership epoch;
- the exact RewardVault and SceneTreasury IDs;
- OutcomePolicy and RunAvatarSnapshot;
- turn, timeout, event, and damage limits;
- escrow, `abandon_loss`, and permanent `has_committed_draw`;
- the `max_reward` reserve withdrawn from RewardVault.

Every template call must supply the pinned SceneVersion and TemplateCap. Finalize and abort also require the exact Profile, Vault, and Treasury; another object under the same Scene Root is insufficient.

The Profile slot and reward reserve address separate concurrency risks: one Soul cannot concurrently mutate one Profile, and concurrent Runs cannot oversell one Vault.

## 5. Randomness and keepers

`resolve_random_turn` follows a fixed order:

1. validate owner/epoch, version/cap identity, phase, and deadline;
2. validate thresholds, damage, resources, event capacity, and arithmetic;
3. lock the threshold, failure HP, success resource, settlement deadline, and transaction digest;
4. create one `RandomGenerator` and draw exactly once from 1 through 100;
5. enter a fixed tail with no assertions, dynamic lookups, object creation, or external callbacks;
6. store the roll, digest, permanent committed flag, refreshed deadline, event, and phase;
7. apply the locked result once in a later call to `settle_committed_random_result<T>`.

Capacity and arithmetic failures therefore occur before the draw, removing a choose-to-abort-after-observing-results channel.

```text
Tx A: draw and lock (the template facade's final rule call)
Tx B: deterministic one-shot settle + read/record/open/continue/finalize
```

Transaction B and subsequent committed APIs may be called by a keeper. They omit only the sender-equals-entry-owner check; live Soul identity, owner, epoch, template, version, phase, and deadline checks remain. Route choice, action submission, and the draw are always owner-only.

Settlement must happen before open, continue, or finalize. A committed result cannot be applied twice. The external template remains part of the review boundary because it still holds `&Random` after the engine call; a valid draw facade must return immediately.

## 6. Finalize and abort

After committed settlement, the template constructs an `OutcomeDelta`. The engine bounds it against both the entry policy and the frozen SceneVersion.

```text
RewardVault --max_reward reserve--> Run
Run Escrow --loss/abandonment-----> exact SceneTreasury
Run Escrow --remainder------------> escrow_provider
Run Reward Reserve --reward-------> owner_at_entry
Run Reward Reserve --unused/abort-> exact RewardVault

Finalize:
  SoloRun.finalized = true
  + clear Profile.active_run_id
  + frozen RunReceipt
  + frozen AcceptedOutcome
  + optional frozen Soul-bound badge / address-owned item
  + optional frozen recoverable Injury fact
```

An abort before the first committed draw refunds all escrow. Once any draw is committed, `has_committed_draw` remains true, so a later timeout or ownership abort deducts the entry-approved `abandon_loss` and refunds the rest. Every abort returns the entire unused reward reserve.

Transaction atomicity and the `finalized` guard prevent duplicate payment or a second Receipt. External games must treat the engine's Run phase, `RunAborted` event, and Receipt as lifecycle facts because permissionless aborts can bypass a game package's own session object.

## 7. Items, Injury, and memory

- `action_digest` is a fixed-size rolling commitment;
- frozen `RunReceipt` is a complete Run fact;
- frozen `AcceptedOutcome` is a namespaced Soul result;
- a bound `GameItem` is a frozen Soul-bound badge keyed by Soul, source Receipt, and SceneVersion;
- an unbound item transfers to an address;
- an Injury is a frozen historical fact, while recovery clears only the Profile pointer.

A new Soul owner can borrow the original Injury and recover after `recover_at_ms`. A single Injury is capped at seven days. P0 does not include mutable durability, equipment storage, or a SoulInventory.

Higher-level Soul owner or delegated-agent flows may write narrative Markdown. The engine receives no general authority to alter a Soul's narrative memory.

## 8. Visual state

Pixels are not stored individually on-chain. SceneVersion pins manifest and content hashes. RunAvatarSnapshot pins image references plus Maker, Recipe, Projection, authorization, and loadout hashes. If an off-chain visual asset disappears, the on-chain Run can still be replayed with a basic representation.

## 9. Release and dependency governance

A fully on-chain release must publish the package and pass the returned UpgradeCap to `0x2::package::make_immutable` in the same PTB. A package original ID does not prove immutability.

Production Scene creation requires all of the following:

- a successful real `--dry-run` for the atomic publish-and-immutable PTB;
- final effects proving exactly one package was published and no UpgradeCap remains;
- publisher UpgradeCap inventory evidence;
- successful upstream `verify-source --verify-deps`;
- reviewed, source-bound, network-specific dependency attestation.

`vendor/soulidity` fixes the compile input, but the recorded mainnet/testnet Soulidity packages still have address-owned compatible-policy UpgradeCaps. An immutable Infinite Flow Engine cannot freeze code behind an upgradeable dependency. Every release must therefore disclose and re-verify that trust boundary.

The checked-in local snapshot provenance, unresolved dependency graph, and missing production source-verification evidence intentionally keep the release gate closed. See [DEPLOYMENT.md](DEPLOYMENT.md).
