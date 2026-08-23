import assert from 'node:assert/strict'
import crypto from 'node:crypto'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import test, { after } from 'node:test'
import { fileURLToPath } from 'node:url'

import {
  assertProductionEvidencePath,
  computeVendorTreeSha256,
  validateDependencyAttestation,
  verifyImmutableRelease,
} from '../verify-immutable-release.mjs'

const testDirectory = path.dirname(fileURLToPath(import.meta.url))
const root = path.resolve(testDirectory, '../..')
const committedVendorRoot = path.join(root, 'vendor/soulidity')
const runtimeRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'infinite-flow-engine-release-gate-'))
const vendorRoot = path.join(runtimeRoot, 'vendor/soulidity')
fs.cpSync(committedVendorRoot, vendorRoot, { recursive: true })

// A valid upstream commit exists only in this runtime-only test snapshot. The committed
// local-snapshot marker must continue to block production evidence.
const upstreamRevision = '1'.repeat(40)
fs.writeFileSync(path.join(vendorRoot, 'SOURCE_REVISION'), `${upstreamRevision}\n`)

const sourceCommit = 'a'.repeat(40)
const moveLockSha256 = crypto
  .createHash('sha256')
  .update(fs.readFileSync(path.join(root, 'Move.lock')))
  .digest('hex')
const publishedTomlSha256 = crypto
  .createHash('sha256')
  .update(fs.readFileSync(path.join(vendorRoot, 'Published.toml')))
  .digest('hex')
const vendorTreeSha256 = computeVendorTreeSha256(vendorRoot)
const sender = '0xadea1910ac0e738dc020247bc5408b57b15f3701026a96098b716a35c3a6c52f'
const packageId = '0x6680f74155dd9f1c2ae0109556e459b1259f80b7597679292a70572887cfb1c0'

function artifactHash(value) {
  return crypto
    .createHash('sha256')
    .update(`${JSON.stringify(value, null, 2)}\n`)
    .digest('hex')
}

const dryRunEvidence = {
  schema: 'soulidity.infinite-flow-engine.ptb-dry-run-evidence.v1',
  mode: 'sui-client-ptb-dry-run',
  network: 'mainnet',
  chain_id: '35834a8a',
  sender,
  source_commit: sourceCommit,
  move_lock_sha256: moveLockSha256,
  package_name: 'infinite_flow_engine',
  atomic_publish_and_immutable: true,
  immutable_call: '0x2::package::make_immutable',
  sui_cli_version: 'sui 1.75.2',
  observed_at: '2026-07-31T02:02:00.000Z',
  result: {
    effects: { status: { status: 'success' } },
    objectChanges: [
      {
        type: 'published',
        packageId: '0x42',
        modules: ['registry', 'runtime'],
      },
    ],
  },
}
const dryRunEvidenceSha256 = artifactHash(dryRunEvidence)

const sourceVerificationEvidence = {
  schema: 'soulidity.infinite-flow-engine.source-verification-evidence.v1',
  mode: 'sui-client-verify-source',
  network: 'mainnet',
  chain_id: '35834a8a',
  package_id: packageId,
  original_id: packageId,
  source_revision: upstreamRevision,
  vendor_tree_sha256: vendorTreeSha256,
  published_toml_sha256: publishedTomlSha256,
  source_commit: sourceCommit,
  move_lock_sha256: moveLockSha256,
  verify_dependencies: true,
  sui_cli_version: 'sui 1.75.2',
  observed_at: '2026-07-31T02:03:00.000Z',
  result: 'VerifySource',
}
const sourceVerificationEvidenceSha256 = artifactHash(sourceVerificationEvidence)

const validAttestation = {
  schema: 'soulidity.infinite-flow-engine.dependencies.v1',
  purpose: 'immutable_release',
  reviewed: true,
  network: 'mainnet',
  chain_id: '35834a8a',
  release_blockers: [],
  release_dry_run: {
    mode: 'sui-client-ptb-dry-run',
    network: 'mainnet',
    chain_id: '35834a8a',
    sender,
    source_commit: sourceCommit,
    move_lock_sha256: moveLockSha256,
    artifact_sha256: dryRunEvidenceSha256,
    observed_at: dryRunEvidence.observed_at,
  },
  dependencies: [
    {
      name: 'Sui',
      chain_id: '35834a8a',
      original_id: '0x2',
      published_at: '0x2',
      trust_model: 'Sui system framework on the attested mainnet chain.',
    },
    {
      name: 'soulidity',
      network: 'mainnet',
      chain_id: '35834a8a',
      original_id: packageId,
      published_at: packageId,
      version: 1,
      source: {
        revision: upstreamRevision,
        vendor_tree_sha256: vendorTreeSha256,
        published_toml_sha256: publishedTomlSha256,
        verification: {
          mode: 'sui-client-verify-source',
          network: 'mainnet',
          chain_id: '35834a8a',
          package_id: packageId,
          original_id: packageId,
          source_revision: upstreamRevision,
          source_commit: sourceCommit,
          move_lock_sha256: moveLockSha256,
          vendor_tree_sha256: vendorTreeSha256,
          verify_dependencies: true,
          artifact_sha256: sourceVerificationEvidenceSha256,
          observed_at: sourceVerificationEvidence.observed_at,
        },
      },
      upgrade_cap: {
        object_id: '0xca2ff2940a628e5d15e7d452604aa0a2777ed147febe012280b54feced1dc701',
        status: 'address_owned',
        owner: '0x840221acb5a4bd05dfd1cfd696c070773270125012f9c7e67e5c334e406712da',
        policy: 0,
        object_version_observed: 863933465,
        digest_observed: 'AQhLcgWZh1hyYM95wBo1qbTXkgGpKPfG9dxDPGGVjfk9',
        observed_at: '2026-07-31T02:00:00.000Z',
      },
      trust_model: 'Upgradeable upstream package controlled by the observed UpgradeCap owner.',
    },
  ],
  reviewer: 'Release Security Operator 0x840221ac',
  reviewed_at: '2026-07-31T02:05:00.000Z',
}

const context = {
  expectedNetwork: 'mainnet',
  expectedChainId: '35834a8a',
  expectedSender: sender,
  vendorRoot,
  sourceCommit,
  moveLockSha256,
  dryRunEvidence,
  dryRunEvidenceSha256,
  sourceVerificationEvidence,
  sourceVerificationEvidenceSha256,
  now: Date.parse('2026-07-31T03:00:00.000Z'),
}

after(() => {
  fs.rmSync(runtimeRoot, { recursive: true, force: true })
})

test('rejects an empty or minimal dependency attestation', () => {
  assert.throws(
    () => validateDependencyAttestation({}, context),
    /schema is invalid/,
  )
  assert.throws(
    () => validateDependencyAttestation({
      schema: 'soulidity.infinite-flow-engine.dependencies.v1',
      reviewed: true,
      dependencies: [],
    }, context),
    /purpose/,
  )
})

test('accepts runtime-only evidence bound to chain, sender, source and both artifacts', () => {
  const evidence = validateDependencyAttestation(validAttestation, context)
  assert.equal(evidence.network, 'mainnet')
  assert.equal(evidence.chainId, '35834a8a')
  assert.equal(evidence.sourceRevision, upstreamRevision)
  assert.equal(evidence.vendorTreeSha256, vendorTreeSha256)
  assert.equal(evidence.dryRunEvidenceSha256, dryRunEvidenceSha256)
  assert.equal(
    evidence.sourceVerificationEvidenceSha256,
    sourceVerificationEvidenceSha256,
  )
})

test('rejects chain, source, sender and blocker mismatches', () => {
  assert.throws(
    () => validateDependencyAttestation(validAttestation, {
      ...context,
      expectedChainId: '4c78adac',
    }),
    /chain_id|current RPC chain/,
  )

  const wrongSource = structuredClone(validAttestation)
  wrongSource.dependencies[1].source.vendor_tree_sha256 = '0'.repeat(64)
  assert.throws(
    () => validateDependencyAttestation(wrongSource, context),
    /source hash/,
  )

  const wrongSender = structuredClone(validAttestation)
  wrongSender.release_dry_run.sender = '0x42'
  assert.throws(
    () => validateDependencyAttestation(wrongSender, context),
    /sender mismatch/,
  )

  const blocked = structuredClone(validAttestation)
  blocked.release_blockers.push({ code: 'DRY_RUN_FAILED' })
  assert.throws(
    () => validateDependencyAttestation(blocked, context),
    /unresolved release blockers/,
  )
})

test('rejects stale chain observations and artifacts', () => {
  assert.throws(
    () => validateDependencyAttestation(validAttestation, {
      ...context,
      now: Date.parse('2026-08-02T03:00:00.000Z'),
    }),
    /older than 24 hours/,
  )

  const staleSource = structuredClone(sourceVerificationEvidence)
  staleSource.observed_at = '2026-07-29T02:03:00.000Z'
  const staleAttestation = structuredClone(validAttestation)
  staleAttestation.dependencies[1].source.verification.observed_at = staleSource.observed_at
  staleAttestation.dependencies[1].source.verification.artifact_sha256 =
    artifactHash(staleSource)
  assert.throws(
    () => validateDependencyAttestation(staleAttestation, {
      ...context,
      sourceVerificationEvidence: staleSource,
      sourceVerificationEvidenceSha256: artifactHash(staleSource),
    }),
    /older than 24 hours/,
  )
})

test('rejects non-production reviewers and dry-run substitution', () => {
  for (const reviewer of [
    'infinite-flow-engine-release-test',
    'fixture reviewer',
    'example approver',
    'synthetic security',
  ]) {
    const attestation = structuredClone(validAttestation)
    attestation.reviewer = reviewer
    assert.throws(
      () => validateDependencyAttestation(attestation, context),
      /production reviewer/,
    )
  }

  const failedDryRun = structuredClone(dryRunEvidence)
  failedDryRun.result.effects.status.status = 'failure'
  assert.throws(
    () => validateDependencyAttestation(validAttestation, {
      ...context,
      dryRunEvidence: failedDryRun,
    }),
    /did not report success/,
  )

  const copiedAttestation = structuredClone(validAttestation)
  copiedAttestation.release_dry_run.source_commit = 'b'.repeat(40)
  assert.throws(
    () => validateDependencyAttestation(copiedAttestation, context),
    /source commit/,
  )
})

test('requires a separate successful source verification bound to the on-chain package', () => {
  const noVerification = structuredClone(validAttestation)
  delete noVerification.dependencies[1].source.verification
  assert.throws(
    () => validateDependencyAttestation(noVerification, context),
    /source\.verification/,
  )

  const failedSource = structuredClone(sourceVerificationEvidence)
  failedSource.result = 'NotVerified'
  assert.throws(
    () => validateDependencyAttestation(validAttestation, {
      ...context,
      sourceVerificationEvidence: failedSource,
    }),
    /did not report success/,
  )

  const wrongPackage = structuredClone(sourceVerificationEvidence)
  wrongPackage.package_id = '0x42'
  assert.throws(
    () => validateDependencyAttestation(validAttestation, {
      ...context,
      sourceVerificationEvidence: wrongPackage,
    }),
    /package ID/,
  )

  const substitutedHash = structuredClone(validAttestation)
  substitutedHash.dependencies[1].source.verification.artifact_sha256 = 'f'.repeat(64)
  assert.throws(
    () => validateDependencyAttestation(substitutedHash, context),
    /artifact hash/,
  )
})

test('committed local snapshot cannot pass as an exact upstream Git revision', () => {
  const productionLike = structuredClone(validAttestation)
  const localRevision = fs
    .readFileSync(path.join(committedVendorRoot, 'SOURCE_REVISION'), 'utf8')
    .trim()
  productionLike.dependencies[1].source.revision = localRevision
  assert.throws(
    () => validateDependencyAttestation(productionLike, {
      ...context,
      vendorRoot: committedVendorRoot,
    }),
    /exact upstream Git commit/,
  )
})

test('production paths reject examples and test fixtures while runtime evidence stays uncommitted', () => {
  const runtimeReleaseDirectory = fs.mkdtempSync(path.join(root, 'release/.runtime-evidence-'))
  const runtimeEvidence = path.join(runtimeReleaseDirectory, 'attestation.json')
  fs.writeFileSync(runtimeEvidence, '{}\n')
  try {
    assert.equal(
      assertProductionEvidencePath(runtimeEvidence, committedVendorRoot, 'attestation'),
      fs.realpathSync(runtimeEvidence),
    )
    assert.throws(
      () => assertProductionEvidencePath(
        path.join(root, 'release/dependency-attestation.example.json'),
        committedVendorRoot,
        'attestation',
      ),
      /test, fixture or example/,
    )
    assert.throws(
      () => assertProductionEvidencePath(
        path.join(testDirectory, 'verify-immutable-release.test.mjs'),
        committedVendorRoot,
        'attestation',
      ),
      /inside release/,
    )
  } finally {
    fs.rmSync(runtimeReleaseDirectory, { recursive: true, force: true })
  }
})

test('publisher requires three untracked artifacts and repeats both live read-only checks', () => {
  const publisher = fs.readFileSync(path.join(root, 'scripts/publish-immutable.sh'), 'utf8')
  assert.match(publisher, /--dry-run-evidence/)
  assert.match(publisher, /--source-verification-evidence/)
  assert.match(publisher, /Release-specific evidence must remain untracked/)
  assert.match(publisher, /git diff --cached --quiet/)
  assert.match(publisher, /LOCKED_EVIDENCE_DIR/)
  assert.match(publisher, /Evidence changed while it was being frozen/)
  assert.match(publisher, /sui client verify-source/)
  assert.match(publisher, /--verify-deps/)
  assert.match(publisher, /--dry-run --json/)
  assert.match(publisher, /sui client object "\$UPGRADE_CAP_ID" --json/)
  assert.match(publisher, /live UpgradeCap owner changed/)
  assert.match(publisher, /live UpgradeCap digest changed/)
  assert.equal(
    fs.existsSync(path.join(testDirectory, 'fixtures/dependency-attestation.mainnet.valid.json')),
    false,
  )
})

test('immutable manifest records both independent artifact hashes', () => {
  const manifestPath = path.join(runtimeRoot, 'immutable-manifest.json')
  const previous = {
    sourceCommit: process.env.SOURCE_COMMIT,
    moveLockSha256: process.env.MOVE_LOCK_SHA256,
    dependencySha256: process.env.DEPENDENCY_ATTESTATION_SHA256,
    sender: process.env.SENDER,
  }
  process.env.SOURCE_COMMIT = sourceCommit
  process.env.MOVE_LOCK_SHA256 = moveLockSha256
  process.env.DEPENDENCY_ATTESTATION_SHA256 = 'd'.repeat(64)
  process.env.SENDER = sender
  try {
    const manifest = verifyImmutableRelease({
      effects: {
        effects: { status: { status: 'success' } },
        digest: '5HueCGU8rMjxEXxiPuD5BDuRaKxNfz9ixKnDsx1Vx',
        objectChanges: [
          {
            type: 'published',
            packageId: '0x42',
            modules: ['registry', 'runtime'],
          },
        ],
      },
      before: [],
      after: [],
      dependencyAttestation: validAttestation,
      dependencyContext: context,
      manifestPath,
    })
    assert.equal(manifest.ptb_dry_run_evidence_sha256, dryRunEvidenceSha256)
    assert.equal(
      manifest.source_verification_evidence_sha256,
      sourceVerificationEvidenceSha256,
    )
    assert.equal(manifest.acceptance.ptb_dry_run_verified, true)
    assert.equal(manifest.acceptance.upstream_source_onchain_verified, true)
    assert.deepEqual(JSON.parse(fs.readFileSync(manifestPath, 'utf8')), manifest)
  } finally {
    for (const [name, value] of [
      ['SOURCE_COMMIT', previous.sourceCommit],
      ['MOVE_LOCK_SHA256', previous.moveLockSha256],
      ['DEPENDENCY_ATTESTATION_SHA256', previous.dependencySha256],
      ['SENDER', previous.sender],
    ]) {
      if (value === undefined) delete process.env[name]
      else process.env[name] = value
    }
  }
})

test('all release schemas and invalid examples remain parseable JSON', () => {
  for (const file of [
    'dependency-attestation.schema.json',
    'dependency-attestation.example.json',
    'immutable-release-manifest.schema.json',
    'ptb-dry-run-evidence.schema.json',
    'source-verification-evidence.schema.json',
    'soulidity-dependency-governance.json',
  ]) {
    assert.doesNotThrow(() => JSON.parse(fs.readFileSync(path.join(root, 'release', file), 'utf8')))
  }

  const governance = JSON.parse(
    fs.readFileSync(path.join(root, 'release/soulidity-dependency-governance.json'), 'utf8'),
  )
  const example = JSON.parse(
    fs.readFileSync(path.join(root, 'release/dependency-attestation.example.json'), 'utf8'),
  )
  assert.equal(governance.reviewed, false)
  assert.ok(governance.release_blockers.length >= 3)
  assert.ok(
    governance.release_blockers.some(
      (blocker) => blocker.code === 'MAINNET_PUBLISH_DRY_RUN_VM_VERIFICATION',
    ),
  )
  assert.ok(
    governance.release_blockers.some(
      (blocker) => blocker.code === 'SOULIDITY_UPSTREAM_GIT_REVISION_MISSING',
    ),
  )
  assert.ok(
    governance.release_blockers.some(
      (blocker) => blocker.code === 'SOULIDITY_ONCHAIN_SOURCE_NOT_VERIFIED',
    ),
  )
  assert.equal(example.reviewed, false)
  assert.match(
    fs.readFileSync(path.join(committedVendorRoot, 'SOURCE_REVISION'), 'utf8'),
    /^local-snapshot-/,
  )
})
