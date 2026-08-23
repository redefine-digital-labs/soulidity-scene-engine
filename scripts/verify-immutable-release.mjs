#!/usr/bin/env node
import crypto from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'
import { pathToFileURL } from 'node:url'

export const MAX_ATTESTATION_AGE_MS = 24 * 60 * 60 * 1000
const MAX_FUTURE_SKEW_MS = 5 * 60 * 1000
const PLACEHOLDER = /\b(?:replace|todo|tbd|unknown|placeholder|example)\b/i
const SHA256 = /^[0-9a-f]{64}$/
const GIT_COMMIT = /^[0-9a-f]{40,64}$/
const CHAIN_ID = /^[0-9a-f]{8}$/
const BASE58_DIGEST = /^[1-9A-HJ-NP-Za-km-z]{32,64}$/
const NON_PRODUCTION_REVIEWER =
  /(?:^|[^a-z0-9])(?:test|fixture|example|sample|dummy|placeholder|synthetic)(?:[^a-z0-9]|$)/i
const NON_PRODUCTION_PATH = /(?:^|[\\/])(?:tests?|fixtures?)(?:[\\/]|$)/i

function fail(message) {
  throw new Error(message)
}

function assert(condition, message) {
  if (!condition) fail(message)
}

function assertObject(value, label) {
  assert(
    value !== null && typeof value === 'object' && !Array.isArray(value),
    `${label} must be an object`,
  )
}

function evidenceString(value, label, minimumLength = 3) {
  assert(typeof value === 'string', `${label} must be a string`)
  const normalized = value.trim()
  assert(normalized.length >= minimumLength, `${label} is empty or too short`)
  assert(!PLACEHOLDER.test(normalized), `${label} contains placeholder text`)
  return normalized
}

function normalizeAddress(value, label) {
  assert(typeof value === 'string' && /^0x[0-9a-fA-F]{1,64}$/.test(value), `${label} is not a Sui address`)
  return `0x${value.slice(2).toLowerCase().padStart(64, '0')}`
}

function normalizeChainId(value, label) {
  assert(typeof value === 'string' && CHAIN_ID.test(value), `${label} must be 8 lowercase hex characters`)
  return value.toLowerCase()
}

function timestampMs(value, label) {
  assert(
    typeof value === 'string'
      && /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{3})?Z$/.test(value),
    `${label} must be an ISO-8601 UTC timestamp`,
  )
  const parsed = Date.parse(value)
  assert(Number.isFinite(parsed), `${label} is not a valid timestamp`)
  return parsed
}

function sha256File(filePath) {
  return crypto.createHash('sha256').update(fs.readFileSync(filePath)).digest('hex')
}

function transactionStatus(value) {
  return value?.effects?.status?.status
    ?? value?.effects?.status
    ?? value?.status?.status
    ?? value?.status
}

function validateAtomicPublishDryRunResult(result, label = 'Release dry-run') {
  assertObject(result, `${label} result`)
  const status = transactionStatus(result)
  assert(status === 'success', `${label} evidence did not report success`)
  const objectChanges = result.objectChanges ?? result.object_changes
  assert(Array.isArray(objectChanges), `${label} result is missing object changes`)
  const published = objectChanges.filter((change) => change?.type === 'published')
  assert(
    published.length === 1,
    `${label} must contain exactly one published package object change`,
  )
  const lingeringCaps = objectChanges.filter((change) => {
    const objectType = change?.objectType ?? change?.object_type
    return typeof objectType === 'string'
      && objectType.endsWith('::package::UpgradeCap')
      && ['created', 'mutated', 'transferred'].includes(change?.type)
  })
  assert(
    lingeringCaps.length === 0,
    `${label} object changes retain an owned UpgradeCap`,
  )
  return published[0]
}

function collectMoveSources(directory, root, result) {
  for (const entry of fs.readdirSync(directory, { withFileTypes: true })) {
    const absolute = path.join(directory, entry.name)
    if (entry.isDirectory()) {
      collectMoveSources(absolute, root, result)
    } else if (entry.isFile() && entry.name.endsWith('.move')) {
      result.push(path.relative(root, absolute).split(path.sep).join('/'))
    }
  }
}

// Deterministic hash of the actual vendored compile input. Provenance prose
// and generated build output are intentionally excluded.
export function computeVendorTreeSha256(vendorRoot) {
  const absoluteRoot = path.resolve(vendorRoot)
  const required = ['Move.toml', 'Move.lock', 'Published.toml', 'SOURCE_REVISION']
  for (const relative of required) {
    assert(fs.statSync(path.join(absoluteRoot, relative)).isFile(), `Missing vendor file: ${relative}`)
  }
  const sourcesDirectory = path.join(absoluteRoot, 'sources')
  assert(fs.statSync(sourcesDirectory).isDirectory(), 'Missing vendor sources directory')
  const files = [...required]
  collectMoveSources(sourcesDirectory, absoluteRoot, files)
  files.sort()
  assert(files.some((file) => file.endsWith('.move')), 'Vendor snapshot has no Move sources')

  const hash = crypto.createHash('sha256')
  for (const relative of files) {
    hash.update(relative)
    hash.update(Buffer.from([0]))
    hash.update(fs.readFileSync(path.join(absoluteRoot, relative)))
    hash.update(Buffer.from([0]))
  }
  return hash.digest('hex')
}

function escapeRegExp(value) {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
}

export function readPublishedNetwork(vendorRoot, network) {
  assert(
    typeof network === 'string' && /^[a-z][a-z0-9_-]{1,31}$/.test(network),
    'Expected network must be a canonical Published.toml environment name',
  )
  const publishedPath = path.join(path.resolve(vendorRoot), 'Published.toml')
  const source = fs.readFileSync(publishedPath, 'utf8')
  const header = new RegExp(`^\\[published\\.${escapeRegExp(network)}\\]\\s*$`, 'm')
  const match = header.exec(source)
  assert(match, `vendor Published.toml has no [published.${network}] entry`)
  const bodyStart = match.index + match[0].length
  const remainder = source.slice(bodyStart)
  const nextSection = /^\s*\[/m.exec(remainder)
  const body = nextSection ? remainder.slice(0, nextSection.index) : remainder
  const values = {}
  for (const line of body.split(/\r?\n/)) {
    const item = /^\s*([a-z0-9-]+)\s*=\s*(.*?)\s*$/.exec(line)
    if (!item) continue
    const [, key, raw] = item
    if (/^".*"$/.test(raw)) values[key] = raw.slice(1, -1)
    else if (/^\d+$/.test(raw)) values[key] = Number(raw)
  }
  for (const key of ['chain-id', 'published-at', 'original-id', 'version', 'upgrade-capability']) {
    assert(values[key] !== undefined, `Published.toml [published.${network}] is missing ${key}`)
  }
  return {
    path: publishedPath,
    chainId: normalizeChainId(values['chain-id'], 'Published.toml chain-id'),
    publishedAt: values['published-at'],
    originalId: values['original-id'],
    version: values.version,
    upgradeCapability: values['upgrade-capability'],
  }
}

export function assertProductionEvidencePath(filePath, vendorRoot, label) {
  const evidenceRealPath = fs.realpathSync(filePath)
  const repositoryRoot = path.resolve(vendorRoot, '../..')
  const releaseRoot = fs.realpathSync(path.join(repositoryRoot, 'release'))
  const relativeToRelease = path.relative(releaseRoot, evidenceRealPath)
  assert(
    relativeToRelease
      && relativeToRelease !== '..'
      && !relativeToRelease.startsWith(`..${path.sep}`)
      && !path.isAbsolute(relativeToRelease),
    `${label} must be a real file inside release/`,
  )
  assert(
    !NON_PRODUCTION_PATH.test(evidenceRealPath)
      && !NON_PRODUCTION_REVIEWER.test(path.basename(evidenceRealPath)),
    `${label} path cannot identify a test, fixture or example`,
  )
  return evidenceRealPath
}

export function validateDependencyAttestation(
  attestation,
  {
    expectedNetwork,
    expectedChainId,
    expectedSender,
    vendorRoot,
    sourceCommit,
    moveLockSha256,
    dryRunEvidence,
    dryRunEvidenceSha256,
    sourceVerificationEvidence,
    sourceVerificationEvidenceSha256,
    now = Date.now(),
    maxObservationAgeMs = MAX_ATTESTATION_AGE_MS,
  },
) {
  assertObject(attestation, 'Dependency attestation')
  assert(
    attestation.schema === 'soulidity.infinite-flow-engine.dependencies.v1',
    'Dependency attestation schema is invalid',
  )
  assert(
    attestation.purpose === 'immutable_release',
    'Dependency attestation purpose must be immutable_release',
  )
  assert(attestation.reviewed === true, 'Dependency attestation must set reviewed=true')
  assert(attestation.network === expectedNetwork, 'Attestation network does not match expected network')
  const currentChainId = normalizeChainId(expectedChainId, 'Current chain identifier')
  assert(
    normalizeChainId(attestation.chain_id, 'Attestation chain_id') === currentChainId,
    'Attestation chain_id does not match the current RPC chain',
  )
  assert(Array.isArray(attestation.release_blockers), 'release_blockers must be an array')
  assert(attestation.release_blockers.length === 0, 'Dependency attestation has unresolved release blockers')

  assert(typeof attestation.reviewer === 'string', 'reviewer must be a string')
  const reviewerCandidate = attestation.reviewer.trim()
  assert(
    !NON_PRODUCTION_REVIEWER.test(reviewerCandidate),
    'reviewer must identify a production reviewer, not a test or fixture identity',
  )
  const reviewer = evidenceString(reviewerCandidate, 'reviewer')
  const reviewedAt = timestampMs(attestation.reviewed_at, 'reviewed_at')
  assert(reviewedAt <= now + MAX_FUTURE_SKEW_MS, 'reviewed_at is in the future')

  const currentSourceCommit = evidenceString(sourceCommit, 'Current source commit', 40)
  assert(GIT_COMMIT.test(currentSourceCommit), 'Current source commit must be a full Git commit')
  assert(
    typeof moveLockSha256 === 'string' && SHA256.test(moveLockSha256),
    'Current Move.lock hash must be lowercase SHA-256',
  )
  const currentSender = normalizeAddress(expectedSender, 'Expected release sender')

  assertObject(dryRunEvidence, 'Dry-run evidence')
  assert(
    typeof dryRunEvidenceSha256 === 'string' && SHA256.test(dryRunEvidenceSha256),
    'Dry-run evidence hash must be lowercase SHA-256',
  )
  assert(
    dryRunEvidence.schema === 'soulidity.infinite-flow-engine.ptb-dry-run-evidence.v1',
    'Dry-run evidence schema is invalid',
  )
  assert(
    dryRunEvidence.mode === 'sui-client-ptb-dry-run',
    'Dry-run evidence must come from sui client ptb --dry-run',
  )
  assert(dryRunEvidence.network === expectedNetwork, 'Dry-run evidence network mismatch')
  assert(
    normalizeChainId(dryRunEvidence.chain_id, 'dry-run evidence chain_id') === currentChainId,
    'Dry-run evidence chain ID mismatch',
  )
  assert(
    normalizeAddress(dryRunEvidence.sender, 'dry-run evidence sender') === currentSender,
    'Dry-run evidence sender mismatch',
  )
  assert(
    dryRunEvidence.source_commit === currentSourceCommit,
    'Dry-run evidence source commit does not match the clean release checkout',
  )
  assert(
    dryRunEvidence.move_lock_sha256 === moveLockSha256,
    'Dry-run evidence Move.lock hash does not match the release checkout',
  )
  assert(
    dryRunEvidence.package_name === 'infinite_flow_engine',
    'Dry-run evidence package_name is invalid',
  )
  assert(
    dryRunEvidence.atomic_publish_and_immutable === true,
    'Dry-run evidence must attest the atomic publish and make_immutable PTB',
  )
  assert(
    dryRunEvidence.immutable_call === '0x2::package::make_immutable',
    'Dry-run evidence immutable call is invalid',
  )
  evidenceString(dryRunEvidence.sui_cli_version, 'dry-run evidence sui_cli_version')
  validateAtomicPublishDryRunResult(dryRunEvidence.result)
  const dryRunArtifactObservedAt = timestampMs(
    dryRunEvidence.observed_at,
    'dry-run evidence observed_at',
  )
  assert(
    dryRunArtifactObservedAt <= now + MAX_FUTURE_SKEW_MS,
    'Dry-run evidence is in the future',
  )
  assert(
    now - dryRunArtifactObservedAt <= maxObservationAgeMs,
    'Dry-run evidence is older than 24 hours',
  )

  assertObject(attestation.release_dry_run, 'release_dry_run')
  const releaseDryRun = attestation.release_dry_run
  assert(
    releaseDryRun.mode === 'sui-client-ptb-dry-run',
    'release_dry_run mode must be sui-client-ptb-dry-run',
  )
  assert(releaseDryRun.network === expectedNetwork, 'release_dry_run network mismatch')
  assert(
    normalizeChainId(releaseDryRun.chain_id, 'release_dry_run.chain_id')
      === currentChainId,
    'release_dry_run chain ID mismatch',
  )
  assert(
    normalizeAddress(releaseDryRun.sender, 'release_dry_run.sender') === currentSender,
    'release_dry_run sender mismatch',
  )
  assert(
    releaseDryRun.source_commit === currentSourceCommit,
    'release_dry_run source commit does not match the clean release checkout',
  )
  assert(
    releaseDryRun.move_lock_sha256 === moveLockSha256,
    'release_dry_run Move.lock hash does not match the release checkout',
  )
  assert(
    releaseDryRun.artifact_sha256 === dryRunEvidenceSha256,
    'release_dry_run artifact hash does not match the supplied evidence',
  )
  const dryRunObservedAt = timestampMs(
    releaseDryRun.observed_at,
    'release_dry_run.observed_at',
  )
  assert(
    dryRunObservedAt === dryRunArtifactObservedAt,
    'release_dry_run observed_at does not match the supplied evidence',
  )
  assert(dryRunObservedAt <= now + MAX_FUTURE_SKEW_MS, 'release dry-run is in the future')
  assert(
    now - dryRunObservedAt <= maxObservationAgeMs,
    'release dry-run evidence is older than 24 hours',
  )
  assert(reviewedAt >= dryRunObservedAt, 'reviewed_at must not precede the release dry-run')

  assert(Array.isArray(attestation.dependencies), 'dependencies must be an array')
  assert(attestation.dependencies.length === 2, 'dependencies must contain exactly Sui and soulidity')
  const dependencies = new Map()
  for (const dependency of attestation.dependencies) {
    assertObject(dependency, 'dependency')
    const name = evidenceString(dependency.name, 'dependency.name')
    assert(!dependencies.has(name), `Duplicate dependency: ${name}`)
    dependencies.set(name, dependency)
  }
  assert(
    dependencies.size === 2 && dependencies.has('Sui') && dependencies.has('soulidity'),
    'dependencies must be the concrete set: Sui, soulidity',
  )

  const published = readPublishedNetwork(vendorRoot, expectedNetwork)
  assert(published.chainId === currentChainId, 'Current RPC chain does not match vendored Published.toml')

  const sui = dependencies.get('Sui')
  assert(
    normalizeAddress(sui.original_id, 'Sui original_id') === normalizeAddress('0x2', 'Sui framework'),
    'Sui original_id must be 0x2',
  )
  assert(
    normalizeAddress(sui.published_at, 'Sui published_at') === normalizeAddress('0x2', 'Sui framework'),
    'Sui published_at must be 0x2',
  )
  assert(
    normalizeChainId(sui.chain_id, 'Sui chain_id') === currentChainId,
    'Sui dependency chain_id mismatch',
  )
  evidenceString(sui.trust_model, 'Sui trust_model', 12)

  const soulidity = dependencies.get('soulidity')
  assert(soulidity.network === expectedNetwork, 'soulidity dependency network mismatch')
  assert(
    normalizeChainId(soulidity.chain_id, 'soulidity chain_id') === currentChainId,
    'soulidity dependency chain_id mismatch',
  )
  assert(
    normalizeAddress(soulidity.original_id, 'soulidity original_id')
      === normalizeAddress(published.originalId, 'Published.toml original-id'),
    'soulidity original_id does not match vendored Published.toml',
  )
  assert(
    normalizeAddress(soulidity.published_at, 'soulidity published_at')
      === normalizeAddress(published.publishedAt, 'Published.toml published-at'),
    'soulidity published_at does not match vendored Published.toml',
  )
  assert(
    Number.isSafeInteger(soulidity.version) && soulidity.version === published.version,
    'soulidity version does not match vendored Published.toml',
  )
  evidenceString(soulidity.trust_model, 'soulidity trust_model', 20)

  assertObject(soulidity.source, 'soulidity source')
  const sourceRevision = evidenceString(soulidity.source.revision, 'soulidity source.revision', 7)
  const vendorRevision = evidenceString(
    fs.readFileSync(path.join(path.resolve(vendorRoot), 'SOURCE_REVISION'), 'utf8'),
    'vendored SOURCE_REVISION',
    7,
  )
  assert(sourceRevision === vendorRevision, 'soulidity source revision does not match the vendor snapshot')
  assert(
    GIT_COMMIT.test(sourceRevision),
    'soulidity source revision must be an exact upstream Git commit; local snapshots and no-git revisions are release blockers',
  )
  assert(
    typeof soulidity.source.vendor_tree_sha256 === 'string'
      && SHA256.test(soulidity.source.vendor_tree_sha256),
    'soulidity source.vendor_tree_sha256 must be lowercase SHA-256',
  )
  assert(
    typeof soulidity.source.published_toml_sha256 === 'string'
      && SHA256.test(soulidity.source.published_toml_sha256),
    'soulidity source.published_toml_sha256 must be lowercase SHA-256',
  )
  const vendorTreeSha256 = computeVendorTreeSha256(vendorRoot)
  const publishedTomlSha256 = sha256File(published.path)
  assert(
    soulidity.source.vendor_tree_sha256 === vendorTreeSha256,
    'soulidity source hash does not match the vendored compile input',
  )
  assert(
    soulidity.source.published_toml_sha256 === publishedTomlSha256,
    'soulidity Published.toml hash evidence is stale or incorrect',
  )

  assertObject(sourceVerificationEvidence, 'Source-verification evidence')
  assert(
    typeof sourceVerificationEvidenceSha256 === 'string'
      && SHA256.test(sourceVerificationEvidenceSha256),
    'Source-verification evidence hash must be lowercase SHA-256',
  )
  assert(
    sourceVerificationEvidence.schema
      === 'soulidity.infinite-flow-engine.source-verification-evidence.v1',
    'Source-verification evidence schema is invalid',
  )
  assert(
    sourceVerificationEvidence.mode === 'sui-client-verify-source',
    'Source-verification evidence must come from sui client verify-source',
  )
  assert(
    sourceVerificationEvidence.result === 'VerifySource',
    'Source-verification evidence did not report success',
  )
  assert(
    sourceVerificationEvidence.verify_dependencies === true,
    'Source verification must include --verify-deps',
  )
  evidenceString(
    sourceVerificationEvidence.sui_cli_version,
    'source-verification evidence sui_cli_version',
  )
  assert(
    sourceVerificationEvidence.network === expectedNetwork,
    'Source-verification evidence network mismatch',
  )
  assert(
    normalizeChainId(
      sourceVerificationEvidence.chain_id,
      'source-verification evidence chain_id',
    ) === currentChainId,
    'Source-verification evidence chain ID mismatch',
  )
  assert(
    normalizeAddress(
      sourceVerificationEvidence.package_id,
      'source-verification evidence package_id',
    ) === normalizeAddress(published.publishedAt, 'Published.toml published-at'),
    'Source-verification evidence package ID does not match vendored Published.toml',
  )
  assert(
    normalizeAddress(
      sourceVerificationEvidence.original_id,
      'source-verification evidence original_id',
    ) === normalizeAddress(published.originalId, 'Published.toml original-id'),
    'Source-verification evidence original ID does not match vendored Published.toml',
  )
  assert(
    sourceVerificationEvidence.source_revision === sourceRevision,
    'Source-verification evidence revision does not match the exact upstream Git commit',
  )
  assert(
    sourceVerificationEvidence.vendor_tree_sha256 === vendorTreeSha256,
    'Source-verification evidence vendor hash does not match the compile input',
  )
  assert(
    sourceVerificationEvidence.published_toml_sha256 === publishedTomlSha256,
    'Source-verification evidence Published.toml hash mismatch',
  )
  assert(
    sourceVerificationEvidence.source_commit === currentSourceCommit,
    'Source-verification evidence source commit does not match the release checkout',
  )
  assert(
    sourceVerificationEvidence.move_lock_sha256 === moveLockSha256,
    'Source-verification evidence Move.lock hash does not match the release checkout',
  )
  const sourceVerificationArtifactObservedAt = timestampMs(
    sourceVerificationEvidence.observed_at,
    'source-verification evidence observed_at',
  )
  assert(
    sourceVerificationArtifactObservedAt <= now + MAX_FUTURE_SKEW_MS,
    'Source-verification evidence is in the future',
  )
  assert(
    now - sourceVerificationArtifactObservedAt <= maxObservationAgeMs,
    'Source-verification evidence is older than 24 hours',
  )

  assertObject(soulidity.source.verification, 'soulidity source.verification')
  const sourceVerification = soulidity.source.verification
  assert(
    sourceVerification.mode === 'sui-client-verify-source',
    'soulidity source.verification mode is invalid',
  )
  assert(
    sourceVerification.network === expectedNetwork,
    'soulidity source.verification network mismatch',
  )
  assert(
    normalizeChainId(
      sourceVerification.chain_id,
      'soulidity source.verification chain_id',
    ) === currentChainId,
    'soulidity source.verification chain ID mismatch',
  )
  assert(
    normalizeAddress(
      sourceVerification.package_id,
      'soulidity source.verification package_id',
    ) === normalizeAddress(published.publishedAt, 'Published.toml published-at'),
    'soulidity source.verification package ID mismatch',
  )
  assert(
    normalizeAddress(
      sourceVerification.original_id,
      'soulidity source.verification original_id',
    ) === normalizeAddress(published.originalId, 'Published.toml original-id'),
    'soulidity source.verification original ID mismatch',
  )
  assert(
    sourceVerification.source_revision === sourceRevision,
    'soulidity source.verification revision mismatch',
  )
  assert(
    sourceVerification.source_commit === currentSourceCommit,
    'soulidity source.verification source commit mismatch',
  )
  assert(
    sourceVerification.move_lock_sha256 === moveLockSha256,
    'soulidity source.verification Move.lock hash mismatch',
  )
  assert(
    sourceVerification.vendor_tree_sha256 === vendorTreeSha256,
    'soulidity source.verification vendor hash mismatch',
  )
  assert(
    sourceVerification.artifact_sha256 === sourceVerificationEvidenceSha256,
    'soulidity source.verification artifact hash does not match the supplied evidence',
  )
  assert(
    sourceVerification.verify_dependencies === true,
    'soulidity source.verification must attest --verify-deps',
  )
  const sourceVerificationObservedAt = timestampMs(
    sourceVerification.observed_at,
    'soulidity source.verification observed_at',
  )
  assert(
    sourceVerificationObservedAt === sourceVerificationArtifactObservedAt,
    'soulidity source.verification observed_at does not match the supplied evidence',
  )
  assert(
    sourceVerificationObservedAt <= now + MAX_FUTURE_SKEW_MS,
    'Source verification is in the future',
  )
  assert(
    now - sourceVerificationObservedAt <= maxObservationAgeMs,
    'Source verification evidence is older than 24 hours',
  )
  assert(
    reviewedAt >= sourceVerificationObservedAt,
    'reviewed_at must not precede the source verification',
  )

  assertObject(soulidity.upgrade_cap, 'soulidity upgrade_cap')
  const upgradeCap = soulidity.upgrade_cap
  assert(
    normalizeAddress(upgradeCap.object_id, 'upgrade_cap.object_id')
      === normalizeAddress(published.upgradeCapability, 'Published.toml upgrade-capability'),
    'Soulidity UpgradeCap ID does not match vendored Published.toml',
  )
  assert(upgradeCap.status === 'address_owned', 'Soulidity UpgradeCap status must be address_owned')
  const upgradeCapOwner = normalizeAddress(upgradeCap.owner, 'upgrade_cap.owner')
  assert(upgradeCapOwner !== normalizeAddress('0x0', 'zero address'), 'UpgradeCap owner cannot be zero')
  assert(
    Number.isSafeInteger(upgradeCap.policy) && [0, 128, 192].includes(upgradeCap.policy),
    'UpgradeCap policy must be a recognized Sui policy (0, 128 or 192)',
  )
  assert(
    Number.isSafeInteger(upgradeCap.object_version_observed)
      && upgradeCap.object_version_observed > 0,
    'upgrade_cap.object_version_observed must be a positive integer',
  )
  assert(
    typeof upgradeCap.digest_observed === 'string'
      && BASE58_DIGEST.test(upgradeCap.digest_observed),
    'upgrade_cap.digest_observed is missing or malformed',
  )
  const observedAt = timestampMs(upgradeCap.observed_at, 'upgrade_cap.observed_at')
  assert(observedAt <= now + MAX_FUTURE_SKEW_MS, 'UpgradeCap observation is in the future')
  assert(now - observedAt <= maxObservationAgeMs, 'UpgradeCap observation is older than 24 hours')
  assert(reviewedAt >= observedAt, 'reviewed_at must not precede the UpgradeCap observation')

  return {
    network: expectedNetwork,
    chainId: currentChainId,
    purpose: attestation.purpose,
    reviewer,
    reviewedAt: attestation.reviewed_at,
    sourceRevision,
    vendorTreeSha256,
    publishedTomlSha256,
    soulidityOriginalId: published.originalId,
    soulidityPublishedAt: published.publishedAt,
    upgradeCapId: published.upgradeCapability,
    upgradeCapOwner,
    upgradeCapPolicy: upgradeCap.policy,
    observedAt: upgradeCap.observed_at,
    dryRunObservedAt: releaseDryRun.observed_at,
    dryRunEvidenceSha256,
    sourceVerificationObservedAt: sourceVerification.observed_at,
    sourceVerificationEvidenceSha256,
  }
}

function readJson(file) {
  return JSON.parse(fs.readFileSync(file, 'utf8'))
}

function walk(value, visit) {
  if (Array.isArray(value)) {
    for (const item of value) walk(item, visit)
    return
  }
  if (value && typeof value === 'object') {
    visit(value)
    for (const child of Object.values(value)) walk(child, visit)
  }
}

function upgradeCapIds(inventory) {
  const ids = new Set()
  for (const entry of Array.isArray(inventory) ? inventory : []) {
    const move = entry?.data?.Move
    const type = move?.type_?.Other
    if (
      type?.module === 'package'
      && type?.name === 'UpgradeCap'
      && Array.isArray(move?.contents)
      && move.contents.length >= 32
    ) {
      const objectId = `0x${move.contents
        .slice(0, 32)
        .map((byte) => byte.toString(16).padStart(2, '0'))
        .join('')}`
      ids.add(objectId)
    }
  }
  walk(inventory, (object) => {
    const objectType = object.objectType ?? object.object_type ?? object.type
    const objectId = object.objectId ?? object.object_id
    if (
      typeof objectType === 'string'
      && objectType.endsWith('::package::UpgradeCap')
      && typeof objectId === 'string'
    ) {
      ids.add(objectId.toLowerCase())
    }
  })
  return [...ids].sort()
}

export function verifyImmutableRelease({
  effects,
  before,
  after,
  dependencyAttestation,
  dependencyContext,
  manifestPath,
}) {
  const dependencyEvidence = validateDependencyAttestation(
    dependencyAttestation,
    dependencyContext,
  )
  const status =
    effects?.effects?.status?.status
    ?? effects?.effects?.status
    ?? effects?.status?.status
    ?? effects?.status
  assert(status === 'success', `Publish transaction did not report success: ${JSON.stringify(status)}`)

  const publishedChanges = []
  const lingeringCaps = []
  for (const change of effects.objectChanges ?? effects.object_changes ?? []) {
    if (change?.type === 'published') publishedChanges.push(change)
    const objectType = change?.objectType ?? change?.object_type
    if (
      typeof objectType === 'string'
      && objectType.endsWith('::package::UpgradeCap')
      && ['created', 'mutated', 'transferred'].includes(change?.type)
    ) {
      lingeringCaps.push(change)
    }
  }
  assert(publishedChanges.length === 1, `Expected exactly one published package, found ${publishedChanges.length}`)
  assert(lingeringCaps.length === 0, 'Effects retain an owned UpgradeCap')

  const beforeCaps = upgradeCapIds(before)
  const afterCaps = upgradeCapIds(after)
  assert(
    JSON.stringify(beforeCaps) === JSON.stringify(afterCaps),
    `Owned UpgradeCap inventory changed: before=${beforeCaps.join(',')} after=${afterCaps.join(',')}`,
  )

  const published = publishedChanges[0]
  const packageId = published.packageId ?? published.package_id
  assert(typeof packageId === 'string', 'Published package ID is missing from object changes')
  const digest = effects.digest ?? effects.transactionDigest ?? effects.transaction_digest
  assert(typeof digest === 'string', 'Transaction digest is missing')
  for (const [name, value] of [
    ['SOURCE_COMMIT', process.env.SOURCE_COMMIT],
    ['MOVE_LOCK_SHA256', process.env.MOVE_LOCK_SHA256],
    ['DEPENDENCY_ATTESTATION_SHA256', process.env.DEPENDENCY_ATTESTATION_SHA256],
    ['SENDER', process.env.SENDER],
  ]) {
    evidenceString(value, name, name.endsWith('SHA256') ? 64 : 3)
  }
  assert(
    process.env.SOURCE_COMMIT === dependencyContext.sourceCommit
      && GIT_COMMIT.test(process.env.SOURCE_COMMIT),
    'Manifest source commit does not match the validated release checkout',
  )
  assert(
    process.env.MOVE_LOCK_SHA256 === dependencyContext.moveLockSha256
      && SHA256.test(process.env.MOVE_LOCK_SHA256),
    'Manifest Move.lock hash does not match the validated release checkout',
  )
  assert(
    SHA256.test(process.env.DEPENDENCY_ATTESTATION_SHA256),
    'Dependency attestation hash must be lowercase SHA-256',
  )
  assert(
    normalizeAddress(process.env.SENDER, 'Manifest sender')
      === normalizeAddress(dependencyContext.expectedSender, 'Validated release sender'),
    'Manifest sender does not match the validated release sender',
  )

  const manifest = {
    schema: 'soulidity.infinite-flow-engine.immutable-release.v1',
    package_name: 'infinite_flow_engine',
    package_id: packageId,
    original_id: packageId,
    publish_tx_digest: digest,
    immutable_call: '0x2::package::make_immutable',
    atomic_publish_and_immutable: true,
    effects_status: status,
    owned_upgrade_caps_before: beforeCaps,
    owned_upgrade_caps_after: afterCaps,
    source_commit: process.env.SOURCE_COMMIT,
    move_lock_sha256: process.env.MOVE_LOCK_SHA256,
    dependency_attestation_sha256: process.env.DEPENDENCY_ATTESTATION_SHA256,
    ptb_dry_run_evidence_sha256: dependencyEvidence.dryRunEvidenceSha256,
    source_verification_evidence_sha256:
      dependencyEvidence.sourceVerificationEvidenceSha256,
    dependency_attestation: dependencyAttestation,
    dependency_evidence: dependencyEvidence,
    sui_environment: dependencyContext.expectedNetwork,
    chain_id: dependencyContext.expectedChainId,
    sender: process.env.SENDER,
    modules: published.modules ?? [],
    verified_at: new Date().toISOString(),
    acceptance: {
      may_create_scene_version: true,
      dependency_governance_reviewed: true,
      dependency_network_bound: true,
      dependency_source_verified: true,
      ptb_dry_run_verified: true,
      upstream_source_onchain_verified: true,
      release_blockers_empty: true,
    },
  }

  fs.writeFileSync(path.resolve(manifestPath), `${JSON.stringify(manifest, null, 2)}\n`, {
    flag: 'wx',
  })
  return manifest
}

function usage() {
  return [
    'Usage:',
    '  verify-immutable-release.mjs --attestation-only <attestation> <dry-run-evidence> <source-verification-evidence> <network> <chain-id> <vendor-root> <source-commit> <move-lock-sha256> <sender>',
    '  verify-immutable-release.mjs <effects> <before> <after> <attestation> <dry-run-evidence> <source-verification-evidence> <manifest> <network> <chain-id> <vendor-root> <source-commit> <move-lock-sha256> <sender>',
  ].join('\n')
}

function main(args) {
  if (args[0] === '--attestation-only') {
    const [
      dependencyPath,
      dryRunEvidencePath,
      sourceVerificationEvidencePath,
      expectedNetwork,
      expectedChainId,
      vendorRoot,
      sourceCommit,
      moveLockSha256,
      expectedSender,
    ] = args.slice(1)
    assert(
      dependencyPath
        && dryRunEvidencePath
        && sourceVerificationEvidencePath
        && expectedNetwork
        && expectedChainId
        && vendorRoot
        && sourceCommit
        && moveLockSha256
        && expectedSender
        && args.length === 10,
      usage(),
    )
    const productionDependencyPath =
      assertProductionEvidencePath(dependencyPath, vendorRoot, 'Dependency attestation')
    const productionDryRunPath =
      assertProductionEvidencePath(dryRunEvidencePath, vendorRoot, 'Dry-run evidence')
    const productionSourceVerificationPath =
      assertProductionEvidencePath(
        sourceVerificationEvidencePath,
        vendorRoot,
        'Source-verification evidence',
      )
    const evidence = validateDependencyAttestation(readJson(productionDependencyPath), {
      expectedNetwork,
      expectedChainId,
      expectedSender,
      vendorRoot,
      sourceCommit,
      moveLockSha256,
      dryRunEvidence: readJson(productionDryRunPath),
      dryRunEvidenceSha256: sha256File(productionDryRunPath),
      sourceVerificationEvidence: readJson(productionSourceVerificationPath),
      sourceVerificationEvidenceSha256: sha256File(productionSourceVerificationPath),
    })
    process.stdout.write(`${JSON.stringify(evidence, null, 2)}\n`)
    return
  }

  const [
    effectsPath,
    beforePath,
    afterPath,
    dependencyPath,
    dryRunEvidencePath,
    sourceVerificationEvidencePath,
    manifestPath,
    expectedNetwork,
    expectedChainId,
    vendorRoot,
    sourceCommit,
    moveLockSha256,
    expectedSender,
  ] = args
  assert(
    args.length === 13 && args.every(Boolean),
    usage(),
  )
  const productionDependencyPath =
    assertProductionEvidencePath(dependencyPath, vendorRoot, 'Dependency attestation')
  const productionDryRunPath =
    assertProductionEvidencePath(dryRunEvidencePath, vendorRoot, 'Dry-run evidence')
  const productionSourceVerificationPath =
    assertProductionEvidencePath(
      sourceVerificationEvidencePath,
      vendorRoot,
      'Source-verification evidence',
    )
  verifyImmutableRelease({
    effects: readJson(effectsPath),
    before: readJson(beforePath),
    after: readJson(afterPath),
    dependencyAttestation: readJson(productionDependencyPath),
    dependencyContext: {
      expectedNetwork,
      expectedChainId,
      expectedSender,
      vendorRoot,
      sourceCommit,
      moveLockSha256,
      dryRunEvidence: readJson(productionDryRunPath),
      dryRunEvidenceSha256: sha256File(productionDryRunPath),
      sourceVerificationEvidence: readJson(productionSourceVerificationPath),
      sourceVerificationEvidenceSha256: sha256File(productionSourceVerificationPath),
    },
    manifestPath,
  })
}

const invokedPath = process.argv[1] ? pathToFileURL(path.resolve(process.argv[1])).href : ''
if (import.meta.url === invokedPath) {
  try {
    main(process.argv.slice(2))
  } catch (error) {
    process.stderr.write(`Release verification failed: ${error.message}\n`)
    process.exitCode = 1
  }
}
