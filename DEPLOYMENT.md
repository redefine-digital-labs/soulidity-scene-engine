# Infinite Flow Engine immutable release procedure

> Status: blocked until the dependency, provenance, source-verification, and mainnet dry-run requirements below are satisfied.

## Acceptance rule

“Fully On-chain release” requires the Engine bytecode to be immutable. A package original ID only
stabilizes type identity; it does not prevent upgrades.

The only accepted initial publication is one PTB:

```text
publish infinite_flow_engine -> upgrade_cap
0x2::package::make_immutable(upgrade_cap)
```

The repository script builds exactly this PTB:

```bash
sui client ptb \
  --publish . \
  --assign upgrade_cap \
  --move-call 0x2::package::make_immutable '' upgrade_cap
```

Do not publish first and plan to destroy the UpgradeCap later. That creates an upgradeable interval
and fails release acceptance.

## 1. Reproducible source

The Engine depends on the committed snapshot at `vendor/soulidity`; it does not read another local
repository. Before release:

```bash
sui move build --warnings-are-errors
sui move test --statistics
cd sdk
npm ci
npm test
npm run typecheck
```

Release execution refuses any modified tracked/staged source and any unrelated untracked file.
Commit the exact source, lock files, vendor snapshot, tests and documentation first. The three
release-specific evidence files are the sole exception: they must stay visible and untracked under
`release/` so their embedded `source_commit` can bind the clean `HEAD` without a self-referential
commit hash.

## 2. Dependency governance attestation

Vendoring fixes compile input, not on-chain governance. The cross-network observation catalog is
`release/soulidity-dependency-governance.json`; it is deliberately **not** a valid release
attestation. Start a network-specific file from
`release/dependency-attestation.example.json`:

- mainnet Soulidity:
  `0x6680f74155dd9f1c2ae0109556e459b1259f80b7597679292a70572887cfb1c0`;
- testnet Soulidity:
  `0x0b79af1ffb805632236370bba9539aacbb8f917e4a26a2761bc189f193b95205`;
- both recorded UpgradeCaps were address-owned with compatible policy at the observation time.

For a release, the verifier requires:

1. exactly the concrete `Sui` and `soulidity` dependency records;
2. canonical network plus the live `sui client chain-identifier`;
3. Soulidity package/original/version/UpgradeCap IDs equal to that network's
   `vendor/soulidity/Published.toml`;
4. an exact upstream Git commit in `SOURCE_REVISION`, plus hashes of the vendored compile tree and
   `Published.toml`; a local snapshot label is never accepted as production provenance;
5. a separate successful `sui client verify-source --verify-deps --json` artifact binding the
   exact revision/tree to the target on-chain Soulidity package, network, chain, Engine commit and
   Engine `Move.lock`;
6. a successful atomic publish + `make_immutable` PTB `--dry-run --json` artifact binding network,
   chain, sender, Engine commit and `Move.lock`; its effects must succeed, contain exactly one
   published package and retain no owned UpgradeCap;
7. a live UpgradeCap object ID, address-owned status, owner, recognized policy, version and digest;
8. both artifacts and `upgrade_cap.observed_at` no older than 24 hours, followed by accountable
   `reviewer`/`reviewed_at`;
9. `release_blockers: []`; a missing list or any unresolved entry fails closed.

Useful read-only checks:

```bash
sui client --client.env mainnet object <UPGRADE_CAP_ID> --json
sui client --client.env testnet object <UPGRADE_CAP_ID> --json
sui client verify-source vendor/soulidity --verify-deps --build-env mainnet --json
```

An immutable Engine cannot make an upgradeable Soulidity dependency immutable. The attestation is a
mandatory disclosed trust boundary, not a substitute for upstream governance.

The executable schemas are `release/dependency-attestation.schema.json`,
`release/ptb-dry-run-evidence.schema.json` and
`release/source-verification-evidence.schema.json`. The release script validates all three artifacts
before sending a publish transaction and repeats the same network/chain/vendor binding while
generating the post-transaction manifest.

### Current release blocker

As observed on 2026-07-31, the mainnet atomic publish dry-run returned
`VMVerificationOrDeserializationError` while the vendored Soulidity graph resolves older
transitive Sui/Kiosk/Walrus/Circle package revisions. The default PTB preview proves command shape,
not VM acceptance. In addition, `vendor/soulidity/SOURCE_REVISION` is currently a
`local-snapshot-...` marker and there is no successful on-chain source-verification artifact. All
three conditions are recorded as blockers in `release/soulidity-dependency-governance.json`; that
catalog remains `reviewed: false`. A production attestation cannot pass until dependency
reconciliation, exact upstream provenance, successful source verification and a successful mainnet
dry-run are independently recorded. No package was published by these read-only checks.

## 3. Preview

The default script mode does not write chain state:

```bash
./scripts/publish-immutable.sh
```

It runs strict Move build/tests and previews:

```text
publish -> assign upgrade_cap -> 0x2::package::make_immutable(upgrade_cap)
```

`--preview` only renders the command plan. It does **not** execute the VM and must never be used as
release evidence.

## 4. Capture release evidence

Only after the current blockers are resolved, commit the exact source, select the target network and
capture both read-only artifacts:

```bash
./scripts/capture-release-evidence.sh \
  --expected-env mainnet \
  --sender <RELEASE_ADDRESS> \
  --source-verification-output release/<NEW_SOURCE_VERIFICATION_EVIDENCE>.json \
  --dry-run-output release/<NEW_PTB_DRY_RUN_EVIDENCE>.json \
  --gas-budget <MIST>
```

The capture script refuses a dirty tree, a non-Git `SOURCE_REVISION`, failed `verify-source`, failed
effects, a missing/extra package publication, or an UpgradeCap retained by the dry-run. It writes
new files exclusively. An accountable reviewer must inspect both artifacts, re-observe the target
UpgradeCap, hash the exact files and create a release-specific attestation from
`dependency-attestation.example.json`. Keep all three release-specific files untracked; the
production publisher accepts no other untracked paths and rejects names containing
the standalone tokens `test`, `fixture`, `example`, `sample`, `dummy`, `placeholder` or
`synthetic`.

## 5. Execute once

Execution is intentionally guarded:

```bash
export INFINITE_FLOW_ENGINE_IMMUTABLE_CONFIRM=publish-and-destroy-upgrade-cap

./scripts/publish-immutable.sh \
  --execute \
  --expected-env mainnet \
  --sender <RELEASE_ADDRESS> \
  --dependency-attestation release/<REVIEWED_DEPENDENCIES>.json \
  --source-verification-evidence release/<SOURCE_VERIFICATION_EVIDENCE>.json \
  --dry-run-evidence release/<PTB_DRY_RUN_EVIDENCE>.json \
  --manifest release/<NEW_IMMUTABLE_RELEASE_MANIFEST>.json \
  --gas-budget <MIST>
```

The manifest path must be new; the script will not overwrite evidence.

The script:

1. asserts clean tracked source, the exact three untracked evidence paths and the active environment;
2. freezes read-only copies of the exact reviewed bytes, reads the current chain identifier and
   fails closed on the attestation plus both artifact hashes;
3. re-queries the attested Soulidity UpgradeCap and requires the reviewed owner, policy, version,
   digest and package binding to still match;
4. re-runs `verify-source --verify-deps` and the full atomic PTB dry-run immediately before writing;
5. captures the sender's owned UpgradeCap inventory;
6. executes publish + `make_immutable` in one PTB;
7. captures the inventory again;
8. verifies transaction success and exactly one package publication;
9. rejects a created/mutated/transferred UpgradeCap in object changes;
10. requires the before/after owned UpgradeCap sets to be identical;
11. repeats attestation validation and writes an exclusive acceptance manifest containing package
    ID, tx digest, source commit, Move.lock hash, network/chain binding and both evidence hashes.

The verifier schema is `release/immutable-release-manifest.schema.json`.

## 6. SceneVersion gate

Do not publish/create any production SceneVersion until all are true:

- `atomic_publish_and_immutable` is `true`;
- effects status is `success`;
- no owned UpgradeCap remains from publication;
- package ID and source commit match the intended release;
- dependency governance is reviewed, fresh, source-bound and has no release blockers;
- a fresh successful PTB dry-run and a distinct successful upstream on-chain source verification
  are hash-bound into the attestation and manifest;
- strict build/tests passed from that commit;
- an independent operator reviewed the transaction digest and manifest.

`SceneVersion.rule_package` uses an original package address to bind a witness type, but that field
does not prove the external game template package is immutable. A fully on-chain Scene must apply
the same atomic publish + `make_immutable` acceptance to its external rule package before
registering the version.

## 7. Failure handling

The two Move calls are atomic: if `make_immutable` fails, publication fails with it. If the chain
transaction succeeds but local effects/inventory verification cannot complete, do not create a
SceneVersion. Re-query the digest and sender inventory independently, regenerate evidence without
republishing, and obtain release review.

This repository contains Move contracts, an SDK, and guarded release tooling. The checked-in
workflow does not publish a package by itself.
