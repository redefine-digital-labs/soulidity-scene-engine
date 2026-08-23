#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERIFY_SCRIPT="$ROOT_DIR/scripts/verify-immutable-release.mjs"
VENDOR_SOULIDITY="$ROOT_DIR/vendor/soulidity"
EXECUTE=0
EXPECTED_ENV=""
SENDER=""
GAS_BUDGET=""
MANIFEST_PATH=""
DEPENDENCY_ATTESTATION=""
DRY_RUN_EVIDENCE=""
SOURCE_VERIFICATION_EVIDENCE=""

usage() {
  echo "Usage:"
  echo "  $0"
  echo "  $0 --execute --expected-env <Published.toml-network> --sender <address> --dependency-attestation <json> --dry-run-evidence <successful-ptb-dry-run-json> --source-verification-evidence <successful-verify-source-json> --manifest <new-file> [--gas-budget <MIST>]"
  echo
  echo "Without --execute, builds/tests and previews the atomic publish + make_immutable PTB."
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --execute)
      EXECUTE=1
      shift
      ;;
    --expected-env)
      EXPECTED_ENV="${2:-}"
      shift 2
      ;;
    --sender)
      SENDER="${2:-}"
      shift 2
      ;;
    --gas-budget)
      GAS_BUDGET="${2:-}"
      shift 2
      ;;
    --manifest)
      MANIFEST_PATH="${2:-}"
      shift 2
      ;;
    --dependency-attestation)
      DEPENDENCY_ATTESTATION="${2:-}"
      shift 2
      ;;
    --dry-run-evidence)
      DRY_RUN_EVIDENCE="${2:-}"
      shift 2
      ;;
    --source-verification-evidence)
      SOURCE_VERIFICATION_EVIDENCE="${2:-}"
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

command -v sui >/dev/null 2>&1 || { echo "sui CLI is required" >&2; exit 1; }
command -v node >/dev/null 2>&1 || { echo "Node.js is required" >&2; exit 1; }

cd "$ROOT_DIR"
sui move build --warnings-are-errors
sui move test
node --test "$ROOT_DIR"/scripts/test/*.test.mjs

PTB=(
  sui client ptb
  --publish "$ROOT_DIR"
  --assign upgrade_cap
  --move-call 0x2::package::make_immutable '' upgrade_cap
)

if [[ "$EXECUTE" -eq 0 ]]; then
  "${PTB[@]}" --preview
  echo
  echo "Preview only. No package was published."
  exit 0
fi

if [[ "${INFINITE_FLOW_ENGINE_IMMUTABLE_CONFIRM:-}" != "publish-and-destroy-upgrade-cap" ]]; then
  echo "Refusing execution. Set INFINITE_FLOW_ENGINE_IMMUTABLE_CONFIRM=publish-and-destroy-upgrade-cap." >&2
  exit 1
fi
if [[ -z "$EXPECTED_ENV" || -z "$SENDER" || -z "$MANIFEST_PATH" || -z "$DEPENDENCY_ATTESTATION" || -z "$DRY_RUN_EVIDENCE" || -z "$SOURCE_VERIFICATION_EVIDENCE" ]]; then
  echo "--execute requires --expected-env, --sender, --dependency-attestation, --dry-run-evidence, --source-verification-evidence and --manifest." >&2
  exit 2
fi
if [[ ! -f "$DEPENDENCY_ATTESTATION" ]]; then
  echo "Dependency attestation does not exist: $DEPENDENCY_ATTESTATION" >&2
  exit 1
fi
if [[ ! -f "$DRY_RUN_EVIDENCE" ]]; then
  echo "Successful dry-run evidence does not exist: $DRY_RUN_EVIDENCE" >&2
  exit 1
fi
if [[ ! -f "$SOURCE_VERIFICATION_EVIDENCE" ]]; then
  echo "Successful source-verification evidence does not exist: $SOURCE_VERIFICATION_EVIDENCE" >&2
  exit 1
fi
RELEASE_ROOT_REAL="$(node -e 'const fs=require("fs"); console.log(fs.realpathSync(process.argv[1]))' "$ROOT_DIR/release")"
ATTESTATION_REAL="$(node -e 'const fs=require("fs"); console.log(fs.realpathSync(process.argv[1]))' "$DEPENDENCY_ATTESTATION")"
DRY_RUN_REAL="$(node -e 'const fs=require("fs"); console.log(fs.realpathSync(process.argv[1]))' "$DRY_RUN_EVIDENCE")"
SOURCE_VERIFICATION_REAL="$(node -e 'const fs=require("fs"); console.log(fs.realpathSync(process.argv[1]))' "$SOURCE_VERIFICATION_EVIDENCE")"
case "$ATTESTATION_REAL" in
  "$RELEASE_ROOT_REAL"/*) ;;
  *)
    echo "Refusing production release: dependency attestation must be inside release/." >&2
    exit 1
    ;;
esac
case "$DRY_RUN_REAL" in
  "$RELEASE_ROOT_REAL"/*) ;;
  *)
    echo "Refusing production release: dry-run evidence must be inside release/." >&2
    exit 1
    ;;
esac
case "$SOURCE_VERIFICATION_REAL" in
  "$RELEASE_ROOT_REAL"/*) ;;
  *)
    echo "Refusing production release: source-verification evidence must be inside release/." >&2
    exit 1
    ;;
esac
ATTESTATION_NAME="$(basename "$ATTESTATION_REAL" | tr '[:upper:]' '[:lower:]')"
DRY_RUN_NAME="$(basename "$DRY_RUN_REAL" | tr '[:upper:]' '[:lower:]')"
SOURCE_VERIFICATION_NAME="$(basename "$SOURCE_VERIFICATION_REAL" | tr '[:upper:]' '[:lower:]')"
NON_PRODUCTION_NAME_PATTERN='(^|[^a-z0-9])(test|fixture|example|sample|dummy|placeholder|synthetic)([^a-z0-9]|$)'
if [[ "$ATTESTATION_NAME" =~ $NON_PRODUCTION_NAME_PATTERN ]]; then
  echo "Refusing production release with a test/fixture/example attestation." >&2
  exit 1
fi
if [[ "$DRY_RUN_NAME" =~ $NON_PRODUCTION_NAME_PATTERN ]]; then
  echo "Refusing production release with test/fixture/example dry-run evidence." >&2
  exit 1
fi
if [[ "$SOURCE_VERIFICATION_NAME" =~ $NON_PRODUCTION_NAME_PATTERN ]]; then
  echo "Refusing production release with test/fixture/example source-verification evidence." >&2
  exit 1
fi
if [[ -e "$MANIFEST_PATH" ]]; then
  echo "Refusing to overwrite existing manifest: $MANIFEST_PATH" >&2
  exit 1
fi
if [[ ! -d "$(dirname "$MANIFEST_PATH")" ]]; then
  echo "Manifest parent directory must already exist: $(dirname "$MANIFEST_PATH")" >&2
  exit 1
fi
if ! git diff --quiet -- || ! git diff --cached --quiet --; then
  echo "Refusing immutable release from modified tracked source." >&2
  exit 1
fi
ATTESTATION_REL="$(node -e 'const path=require("path"); console.log(path.relative(process.argv[1], process.argv[2]).split(path.sep).join("/"))' "$ROOT_DIR" "$ATTESTATION_REAL")"
DRY_RUN_REL="$(node -e 'const path=require("path"); console.log(path.relative(process.argv[1], process.argv[2]).split(path.sep).join("/"))' "$ROOT_DIR" "$DRY_RUN_REAL")"
SOURCE_VERIFICATION_REL="$(node -e 'const path=require("path"); console.log(path.relative(process.argv[1], process.argv[2]).split(path.sep).join("/"))' "$ROOT_DIR" "$SOURCE_VERIFICATION_REAL")"
for EVIDENCE_REL in "$ATTESTATION_REL" "$DRY_RUN_REL" "$SOURCE_VERIFICATION_REL"; do
  if git ls-files --error-unmatch -- "$EVIDENCE_REL" >/dev/null 2>&1; then
    echo "Release-specific evidence must remain untracked to avoid a source-commit self-reference: $EVIDENCE_REL" >&2
    exit 1
  fi
  if [[ "$(git ls-files --others --exclude-standard -- "$EVIDENCE_REL")" != "$EVIDENCE_REL" ]]; then
    echo "Release-specific evidence must be a visible untracked file: $EVIDENCE_REL" >&2
    exit 1
  fi
done
while IFS= read -r -d '' UNTRACKED_PATH; do
  case "$UNTRACKED_PATH" in
    "$ATTESTATION_REL"|"$DRY_RUN_REL"|"$SOURCE_VERIFICATION_REL") ;;
    *)
      echo "Refusing immutable release with unrelated untracked file: $UNTRACKED_PATH" >&2
      exit 1
      ;;
  esac
done < <(git ls-files --others --exclude-standard -z)

ACTIVE_ENV="$(sui client active-env)"
if [[ "$ACTIVE_ENV" != "$EXPECTED_ENV" ]]; then
  echo "Active Sui environment '$ACTIVE_ENV' does not match '$EXPECTED_ENV'." >&2
  exit 1
fi
CURRENT_CHAIN_ID="$(sui client chain-identifier)"
if [[ -z "$CURRENT_CHAIN_ID" ]]; then
  echo "Unable to read the current Sui chain identifier." >&2
  exit 1
fi
SOURCE_COMMIT="$(git rev-parse HEAD)"
MOVE_LOCK_SHA256="$(shasum -a 256 Move.lock | awk '{print $1}')"

# Freeze the exact reviewed bytes before validation so a concurrent edit cannot make the
# preflight review and the post-transaction manifest describe different evidence.
TEMP_DIR="$(mktemp -d)"
LOCKED_EVIDENCE_DIR="$(mktemp -d "$ROOT_DIR/release/.locked-evidence.XXXXXX")"
trap 'rm -rf -- "$TEMP_DIR" "$LOCKED_EVIDENCE_DIR"' EXIT
LOCKED_ATTESTATION="$LOCKED_EVIDENCE_DIR/attestation.json"
LOCKED_DRY_RUN_EVIDENCE="$LOCKED_EVIDENCE_DIR/ptb-dry-run.json"
LOCKED_SOURCE_VERIFICATION_EVIDENCE="$LOCKED_EVIDENCE_DIR/source-verification.json"
cp -- "$ATTESTATION_REAL" "$LOCKED_ATTESTATION"
cp -- "$DRY_RUN_REAL" "$LOCKED_DRY_RUN_EVIDENCE"
cp -- "$SOURCE_VERIFICATION_REAL" "$LOCKED_SOURCE_VERIFICATION_EVIDENCE"
chmod 400 \
  "$LOCKED_ATTESTATION" \
  "$LOCKED_DRY_RUN_EVIDENCE" \
  "$LOCKED_SOURCE_VERIFICATION_EVIDENCE"
ORIGINAL_EVIDENCE_PATHS=("$ATTESTATION_REAL" "$DRY_RUN_REAL" "$SOURCE_VERIFICATION_REAL")
LOCKED_EVIDENCE_PATHS=(
  "$LOCKED_ATTESTATION"
  "$LOCKED_DRY_RUN_EVIDENCE"
  "$LOCKED_SOURCE_VERIFICATION_EVIDENCE"
)
for EVIDENCE_INDEX in 0 1 2; do
  ORIGINAL_PATH="${ORIGINAL_EVIDENCE_PATHS[$EVIDENCE_INDEX]}"
  LOCKED_PATH="${LOCKED_EVIDENCE_PATHS[$EVIDENCE_INDEX]}"
  ORIGINAL_SHA256="$(shasum -a 256 "$ORIGINAL_PATH" | awk '{print $1}')"
  LOCKED_SHA256="$(shasum -a 256 "$LOCKED_PATH" | awk '{print $1}')"
  if [[ "$ORIGINAL_SHA256" != "$LOCKED_SHA256" ]]; then
    echo "Evidence changed while it was being frozen: $ORIGINAL_PATH" >&2
    exit 1
  fi
done

# Validate the release gate before any irreversible chain transaction.
node "$VERIFY_SCRIPT" \
  --attestation-only \
  "$LOCKED_ATTESTATION" \
  "$LOCKED_DRY_RUN_EVIDENCE" \
  "$LOCKED_SOURCE_VERIFICATION_EVIDENCE" \
  "$EXPECTED_ENV" \
  "$CURRENT_CHAIN_ID" \
  "$VENDOR_SOULIDITY" \
  "$SOURCE_COMMIT" \
  "$MOVE_LOCK_SHA256" \
  "$SENDER"

DEPENDENCY_ATTESTATION_SHA256="$(shasum -a 256 "$LOCKED_ATTESTATION" | awk '{print $1}')"

# Re-run both read-only chain checks immediately before the irreversible transaction. The
# reviewed artifacts remain the durable audit record; these live checks prevent execution
# against state that already fails the same gates.
UPGRADE_CAP_ID="$(node -e '
  const fs = require("fs")
  const attestation = JSON.parse(fs.readFileSync(process.argv[1], "utf8"))
  const soulidity = attestation.dependencies.find((dependency) => dependency.name === "soulidity")
  if (!soulidity?.upgrade_cap?.object_id) throw new Error("attested Soulidity UpgradeCap ID is missing")
  process.stdout.write(soulidity.upgrade_cap.object_id)
' "$LOCKED_ATTESTATION")"
sui client object "$UPGRADE_CAP_ID" --json > "$TEMP_DIR/live-upgrade-cap.json"
node -e '
  const fs = require("fs")
  const normalize = (value) => {
    if (typeof value !== "string" || !/^0x[0-9a-fA-F]{1,64}$/.test(value)) {
      throw new Error(`invalid Sui address: ${JSON.stringify(value)}`)
    }
    return `0x${value.slice(2).toLowerCase().padStart(64, "0")}`
  }
  const attestation = JSON.parse(fs.readFileSync(process.argv[1], "utf8"))
  const live = JSON.parse(fs.readFileSync(process.argv[2], "utf8"))
  const expected = attestation.dependencies.find((dependency) => dependency.name === "soulidity")
  const cap = expected.upgrade_cap
  if (normalize(live.objectId) !== normalize(cap.object_id)) throw new Error("live UpgradeCap ID changed")
  if (typeof live.objType !== "string" || !live.objType.endsWith("::package::UpgradeCap")) {
    throw new Error("attested object is no longer an UpgradeCap")
  }
  if (!live.owner?.AddressOwner) throw new Error("Soulidity UpgradeCap is no longer address-owned")
  if (normalize(live.owner.AddressOwner) !== normalize(cap.owner)) throw new Error("live UpgradeCap owner changed")
  if (Number(live.content?.policy) !== cap.policy) throw new Error("live UpgradeCap policy changed")
  if (Number(live.version) !== cap.object_version_observed) throw new Error("live UpgradeCap object version changed")
  if (live.digest !== cap.digest_observed) throw new Error("live UpgradeCap digest changed")
  if (normalize(live.content?.package) !== normalize(expected.published_at)) {
    throw new Error("live UpgradeCap package binding changed")
  }
' "$LOCKED_ATTESTATION" "$TEMP_DIR/live-upgrade-cap.json"

sui client verify-source \
  "$VENDOR_SOULIDITY" \
  --verify-deps \
  --warnings-are-errors \
  --build-env "$EXPECTED_ENV" \
  --json > "$TEMP_DIR/live-source-verification.json"
node -e '
  const fs = require("fs")
  const result = JSON.parse(fs.readFileSync(process.argv[1], "utf8"))
  if (result !== "VerifySource") throw new Error("live source verification did not succeed")
' "$TEMP_DIR/live-source-verification.json"

LIVE_DRY_RUN=("${PTB[@]}")
if [[ -n "$GAS_BUDGET" ]]; then
  LIVE_DRY_RUN+=(--gas-budget "$GAS_BUDGET")
fi
LIVE_DRY_RUN+=(--sender "$SENDER" --dry-run --json)
"${LIVE_DRY_RUN[@]}" > "$TEMP_DIR/live-dry-run.json"
node -e '
  const fs = require("fs")
  const result = JSON.parse(fs.readFileSync(process.argv[1], "utf8"))
  const status = result?.effects?.status?.status ?? result?.effects?.status ?? result?.status?.status ?? result?.status
  if (status !== "success") throw new Error(`live PTB dry-run failed: ${JSON.stringify(status)}`)
  const changes = result.objectChanges ?? result.object_changes
  if (!Array.isArray(changes)) throw new Error("live PTB dry-run is missing object changes")
  if (changes.filter((change) => change?.type === "published").length !== 1) {
    throw new Error("live PTB dry-run must contain exactly one published package")
  }
  const lingering = changes.filter((change) => {
    const type = change?.objectType ?? change?.object_type
    return typeof type === "string"
      && type.endsWith("::package::UpgradeCap")
      && ["created", "mutated", "transferred"].includes(change?.type)
  })
  if (lingering.length !== 0) throw new Error("live PTB dry-run retains an owned UpgradeCap")
' "$TEMP_DIR/live-dry-run.json"

sui client objects "$SENDER" --json > "$TEMP_DIR/objects-before.json"

if [[ -n "$GAS_BUDGET" ]]; then
  PTB+=(--gas-budget "$GAS_BUDGET")
fi
PTB+=(--sender "$SENDER" --json)
"${PTB[@]}" > "$TEMP_DIR/effects.json"

sui client objects "$SENDER" --json > "$TEMP_DIR/objects-after.json"

SOURCE_COMMIT="$SOURCE_COMMIT" \
MOVE_LOCK_SHA256="$MOVE_LOCK_SHA256" \
DEPENDENCY_ATTESTATION_SHA256="$DEPENDENCY_ATTESTATION_SHA256" \
SENDER="$SENDER" \
node "$VERIFY_SCRIPT" \
  "$TEMP_DIR/effects.json" \
  "$TEMP_DIR/objects-before.json" \
  "$TEMP_DIR/objects-after.json" \
  "$LOCKED_ATTESTATION" \
  "$LOCKED_DRY_RUN_EVIDENCE" \
  "$LOCKED_SOURCE_VERIFICATION_EVIDENCE" \
  "$MANIFEST_PATH" \
  "$EXPECTED_ENV" \
  "$CURRENT_CHAIN_ID" \
  "$VENDOR_SOULIDITY" \
  "$SOURCE_COMMIT" \
  "$MOVE_LOCK_SHA256" \
  "$SENDER"

echo "Immutable release verified. Acceptance manifest: $MANIFEST_PATH"
echo "Do not create a SceneVersion until this verification has succeeded."
