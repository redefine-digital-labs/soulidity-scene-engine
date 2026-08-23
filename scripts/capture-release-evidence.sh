#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERIFY_SCRIPT="$ROOT_DIR/scripts/verify-immutable-release.mjs"
VENDOR_SOULIDITY="$ROOT_DIR/vendor/soulidity"
EXPECTED_ENV=""
SENDER=""
DRY_RUN_OUTPUT=""
SOURCE_VERIFICATION_OUTPUT=""
GAS_BUDGET=""

usage() {
  echo "Usage:"
  echo "  $0 --expected-env <Published.toml-network> --sender <address> --dry-run-output <new-release-json> --source-verification-output <new-release-json> [--gas-budget <MIST>]"
  echo
  echo "Runs read-only PTB dry-run and upstream source verification checks, then writes two bound evidence envelopes."
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --expected-env)
      EXPECTED_ENV="${2:-}"
      shift 2
      ;;
    --sender)
      SENDER="${2:-}"
      shift 2
      ;;
    --dry-run-output)
      DRY_RUN_OUTPUT="${2:-}"
      shift 2
      ;;
    --source-verification-output)
      SOURCE_VERIFICATION_OUTPUT="${2:-}"
      shift 2
      ;;
    --gas-budget)
      GAS_BUDGET="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "$EXPECTED_ENV" || -z "$SENDER" || -z "$DRY_RUN_OUTPUT" || -z "$SOURCE_VERIFICATION_OUTPUT" ]]; then
  usage >&2
  exit 2
fi
command -v sui >/dev/null 2>&1 || { echo "sui CLI is required" >&2; exit 1; }
command -v node >/dev/null 2>&1 || { echo "Node.js is required" >&2; exit 1; }

cd "$ROOT_DIR"
if [[ -n "$(git status --porcelain --untracked-files=normal)" ]]; then
  echo "Refusing evidence capture from a dirty or untracked source tree." >&2
  exit 1
fi
if [[ -e "$DRY_RUN_OUTPUT" || -e "$SOURCE_VERIFICATION_OUTPUT" ]]; then
  echo "Evidence output paths must be new files." >&2
  exit 1
fi

RELEASE_ROOT_REAL="$(node -e 'const fs=require("fs"); console.log(fs.realpathSync(process.argv[1]))' "$ROOT_DIR/release")"
for OUTPUT_PATH in "$DRY_RUN_OUTPUT" "$SOURCE_VERIFICATION_OUTPUT"; do
  OUTPUT_PARENT="$(node -e 'const fs=require("fs"),path=require("path"); console.log(fs.realpathSync(path.dirname(process.argv[1])))' "$OUTPUT_PATH")"
  case "$OUTPUT_PARENT/" in
    "$RELEASE_ROOT_REAL/"*) ;;
    *)
      echo "Evidence output must be created inside release/: $OUTPUT_PATH" >&2
      exit 1
      ;;
  esac
  OUTPUT_NAME="$(basename "$OUTPUT_PATH" | tr '[:upper:]' '[:lower:]')"
  NON_PRODUCTION_NAME_PATTERN='(^|[^a-z0-9])(test|fixture|example|sample|dummy|placeholder|synthetic)([^a-z0-9]|$)'
  if [[ "$OUTPUT_NAME" =~ $NON_PRODUCTION_NAME_PATTERN ]]; then
    echo "Evidence output filename cannot identify non-production evidence: $OUTPUT_PATH" >&2
    exit 1
  fi
done

ACTIVE_ENV="$(sui client active-env)"
if [[ "$ACTIVE_ENV" != "$EXPECTED_ENV" ]]; then
  echo "Active Sui environment '$ACTIVE_ENV' does not match '$EXPECTED_ENV'." >&2
  exit 1
fi
CURRENT_CHAIN_ID="$(sui client chain-identifier)"
SOURCE_COMMIT="$(git rev-parse HEAD)"
MOVE_LOCK_SHA256="$(shasum -a 256 Move.lock | awk '{print $1}')"
SOURCE_REVISION="$(tr -d '[:space:]' < "$VENDOR_SOULIDITY/SOURCE_REVISION")"
if [[ ! "$SOURCE_REVISION" =~ ^[0-9a-f]{40}$ && ! "$SOURCE_REVISION" =~ ^[0-9a-f]{64}$ ]]; then
  echo "Vendored Soulidity SOURCE_REVISION is not an exact upstream Git commit; evidence capture is blocked." >&2
  exit 1
fi

PUBLISHED_JSON="$(
  node --input-type=module -e '
    import crypto from "node:crypto"
    import fs from "node:fs"
    import path from "node:path"
    const { computeVendorTreeSha256, readPublishedNetwork } = await import(process.argv[1])
    const vendorRoot = process.argv[2]
    const published = readPublishedNetwork(vendorRoot, process.argv[3])
    process.stdout.write(JSON.stringify({
      chainId: published.chainId,
      packageId: published.publishedAt,
      originalId: published.originalId,
      vendorTreeSha256: computeVendorTreeSha256(vendorRoot),
      publishedTomlSha256: crypto
        .createHash("sha256")
        .update(fs.readFileSync(path.join(vendorRoot, "Published.toml")))
        .digest("hex"),
    }))
  ' "file://$VERIFY_SCRIPT" "$VENDOR_SOULIDITY" "$EXPECTED_ENV"
)"
PUBLISHED_CHAIN_ID="$(node -e 'process.stdout.write(JSON.parse(process.argv[1]).chainId)' "$PUBLISHED_JSON")"
if [[ "$CURRENT_CHAIN_ID" != "$PUBLISHED_CHAIN_ID" ]]; then
  echo "Current chain '$CURRENT_CHAIN_ID' does not match vendor Published.toml '$PUBLISHED_CHAIN_ID'." >&2
  exit 1
fi
SUI_CLI_VERSION="$(sui --version)"
TEMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TEMP_DIR"' EXIT

sui client verify-source \
  "$VENDOR_SOULIDITY" \
  --verify-deps \
  --warnings-are-errors \
  --build-env "$EXPECTED_ENV" \
  --json > "$TEMP_DIR/source-verification-result.json"
node -e '
  const fs = require("fs")
  const result = JSON.parse(fs.readFileSync(process.argv[1], "utf8"))
  if (result !== "VerifySource") throw new Error("source verification did not succeed")
' "$TEMP_DIR/source-verification-result.json"
SOURCE_OBSERVED_AT="$(date -u +"%Y-%m-%dT%H:%M:%S.000Z")"

PTB=(
  sui client ptb
  --publish "$ROOT_DIR"
  --assign upgrade_cap
  --move-call 0x2::package::make_immutable '' upgrade_cap
)
if [[ -n "$GAS_BUDGET" ]]; then
  PTB+=(--gas-budget "$GAS_BUDGET")
fi
PTB+=(--sender "$SENDER" --dry-run --json)
"${PTB[@]}" > "$TEMP_DIR/dry-run-result.json"
node -e '
  const fs = require("fs")
  const result = JSON.parse(fs.readFileSync(process.argv[1], "utf8"))
  const status = result?.effects?.status?.status ?? result?.effects?.status ?? result?.status?.status ?? result?.status
  if (status !== "success") throw new Error(`PTB dry-run failed: ${JSON.stringify(status)}`)
  const changes = result.objectChanges ?? result.object_changes
  if (!Array.isArray(changes)) throw new Error("PTB dry-run is missing object changes")
  if (changes.filter((change) => change?.type === "published").length !== 1) {
    throw new Error("PTB dry-run must contain exactly one published package")
  }
  const lingering = changes.filter((change) => {
    const type = change?.objectType ?? change?.object_type
    return typeof type === "string"
      && type.endsWith("::package::UpgradeCap")
      && ["created", "mutated", "transferred"].includes(change?.type)
  })
  if (lingering.length !== 0) throw new Error("PTB dry-run retains an owned UpgradeCap")
' "$TEMP_DIR/dry-run-result.json"
DRY_RUN_OBSERVED_AT="$(date -u +"%Y-%m-%dT%H:%M:%S.000Z")"

node -e '
  const fs = require("fs")
  const published = JSON.parse(process.argv[1])
  const sourceResult = JSON.parse(fs.readFileSync(process.argv[2], "utf8"))
  const dryRunResult = JSON.parse(fs.readFileSync(process.argv[3], "utf8"))
  const [
    sourceOutput,
    dryRunOutput,
    network,
    chainId,
    sender,
    sourceCommit,
    moveLockSha256,
    sourceRevision,
    sourceObservedAt,
    dryRunObservedAt,
    suiCliVersion,
  ] = process.argv.slice(4)
  const sourceEvidence = {
    schema: "soulidity.infinite-flow-engine.source-verification-evidence.v1",
    mode: "sui-client-verify-source",
    network,
    chain_id: chainId,
    package_id: published.packageId,
    original_id: published.originalId,
    source_revision: sourceRevision,
    vendor_tree_sha256: published.vendorTreeSha256,
    published_toml_sha256: published.publishedTomlSha256,
    source_commit: sourceCommit,
    move_lock_sha256: moveLockSha256,
    verify_dependencies: true,
    sui_cli_version: suiCliVersion,
    observed_at: sourceObservedAt,
    result: sourceResult,
  }
  const dryRunEvidence = {
    schema: "soulidity.infinite-flow-engine.ptb-dry-run-evidence.v1",
    mode: "sui-client-ptb-dry-run",
    network,
    chain_id: chainId,
    sender,
    source_commit: sourceCommit,
    move_lock_sha256: moveLockSha256,
    package_name: "infinite_flow_engine",
    atomic_publish_and_immutable: true,
    immutable_call: "0x2::package::make_immutable",
    sui_cli_version: suiCliVersion,
    observed_at: dryRunObservedAt,
    result: dryRunResult,
  }
  fs.writeFileSync(sourceOutput, `${JSON.stringify(sourceEvidence, null, 2)}\n`, { flag: "wx" })
  try {
    fs.writeFileSync(dryRunOutput, `${JSON.stringify(dryRunEvidence, null, 2)}\n`, { flag: "wx" })
  } catch (error) {
    fs.unlinkSync(sourceOutput)
    throw error
  }
' \
  "$PUBLISHED_JSON" \
  "$TEMP_DIR/source-verification-result.json" \
  "$TEMP_DIR/dry-run-result.json" \
  "$SOURCE_VERIFICATION_OUTPUT" \
  "$DRY_RUN_OUTPUT" \
  "$EXPECTED_ENV" \
  "$CURRENT_CHAIN_ID" \
  "$SENDER" \
  "$SOURCE_COMMIT" \
  "$MOVE_LOCK_SHA256" \
  "$SOURCE_REVISION" \
  "$SOURCE_OBSERVED_AT" \
  "$DRY_RUN_OBSERVED_AT" \
  "$SUI_CLI_VERSION"

echo "Read-only evidence captured:"
echo "  $SOURCE_VERIFICATION_OUTPUT"
echo "  $DRY_RUN_OUTPUT"
echo "An accountable reviewer must validate and hash both artifacts in a release-specific attestation."
