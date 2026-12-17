#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PUBLISH_SCRIPT="${SCRIPT_DIR}/publish-release-tags.sh"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

assert_eq() {
  local expected="$1"
  local actual="$2"
  local label="$3"
  if [[ "$expected" != "$actual" ]]; then
    echo "FAIL [${label}]: expected '${expected}', got '${actual}'" >&2
    exit 1
  fi
}

BARE="${TMP_ROOT}/helm.git"
WORK="${TMP_ROOT}/helm-work"
git init --bare -q "$BARE"
git clone -q "$BARE" "$WORK"
git -C "$WORK" config user.name "Test Runner"
git -C "$WORK" config user.email "test@example.com"
git -C "$WORK" checkout -q -b stable/v_2026_3_x
printf 'version: 3.2.2\nappVersion: "2026.3.1"\n' > "${WORK}/Chart.yaml"
git -C "$WORK" add Chart.yaml
git -C "$WORK" commit -q -m "Upgrade NLW to 2026.3.1 (chart 3.2.2)"
REL1_SHA="$(git -C "$WORK" rev-parse HEAD)"
git -C "$WORK" push -q -u origin stable/v_2026_3_x

echo "=== Test 1: Creates immutable chart tag and annotated latest-v-2026-3-x ==="
OUT1="${TMP_ROOT}/out1.txt"
(cd "$WORK" && \
  GITHUB_OUTPUT="$OUT1" \
  INPUT_BRANCH="stable/v_2026_3_x" \
  INPUT_VERSION="3.2.2" \
  INPUT_PUSH="true" \
  bash "$PUBLISH_SCRIPT")

assert_eq "true" "$(grep '^updated=' "$OUT1" | cut -d= -f2-)" "updated"
assert_eq "3.2.2" "$(grep '^immutable-tag=' "$OUT1" | cut -d= -f2-)" "immutable-tag"
assert_eq "latest-v-2026-3-x" "$(grep '^latest-tag=' "$OUT1" | cut -d= -f2-)" "latest-tag"
assert_eq "$REL1_SHA" "$(git -C "$BARE" rev-parse 'refs/tags/3.2.2^{commit}')" "immutable tag pushed"
assert_eq "tag" "$(git -C "$BARE" cat-file -t refs/tags/latest-v-2026-3-x)" "latest tag is annotated"
assert_eq "$REL1_SHA" "$(git -C "$BARE" rev-parse 'refs/tags/latest-v-2026-3-x^{commit}')" "latest tag points to release"

ANN1="$(git -C "$BARE" tag -l --format='%(contents)' latest-v-2026-3-x)"
assert_eq "stable/v_2026_3_x" "$(printf '%s' "$ANN1" | jq -r '.branch')" "branch"
assert_eq "3.2.2" "$(printf '%s' "$ANN1" | jq -r '.version')" "version"
assert_eq "3.2.2" "$(printf '%s' "$ANN1" | jq -r '.tag')" "tag"
assert_eq "$REL1_SHA" "$(printf '%s' "$ANN1" | jq -r '.baselineCommitSha')" "baselineCommitSha"
echo "PASS Test 1"

echo "=== Test 2: Subsequent patch 3.2.3 force-updates latest-v-2026-3-x and preserves 3.2.2 ==="
printf 'version: 3.2.3\nappVersion: "2026.3.2"\n' > "${WORK}/Chart.yaml"
git -C "$WORK" add Chart.yaml
git -C "$WORK" commit -q -m "Upgrade NLW to 2026.3.2 (chart 3.2.3)"
REL2_SHA="$(git -C "$WORK" rev-parse HEAD)"
git -C "$WORK" push -q origin stable/v_2026_3_x

(cd "$WORK" && \
  INPUT_BRANCH="stable/v_2026_3_x" \
  INPUT_VERSION="3.2.3" \
  INPUT_PUSH="true" \
  bash "$PUBLISH_SCRIPT")

assert_eq "$REL1_SHA" "$(git -C "$BARE" rev-parse 'refs/tags/3.2.2^{commit}')" "3.2.2 preserved"
assert_eq "$REL2_SHA" "$(git -C "$BARE" rev-parse 'refs/tags/3.2.3^{commit}')" "3.2.3 created"
assert_eq "$REL2_SHA" "$(git -C "$BARE" rev-parse 'refs/tags/latest-v-2026-3-x^{commit}')" "latest moved to 3.2.3"
ANN2="$(git -C "$BARE" tag -l --format='%(contents)' latest-v-2026-3-x)"
assert_eq "3.2.3" "$(printf '%s' "$ANN2" | jq -r '.version')" "updated version"
echo "PASS Test 2"

echo "=== Test 3: Idempotent re-run on existing immutable tag 3.2.3 ==="
(cd "$WORK" && \
  INPUT_BRANCH="stable/v_2026_3_x" \
  INPUT_VERSION="3.2.3" \
  INPUT_PUSH="true" \
  bash "$PUBLISH_SCRIPT")
assert_eq "$REL2_SHA" "$(git -C "$BARE" rev-parse 'refs/tags/3.2.3^{commit}')" "3.2.3 unchanged"
assert_eq "$REL2_SHA" "$(git -C "$BARE" rev-parse 'refs/tags/latest-v-2026-3-x^{commit}')" "latest unchanged"
echo "PASS Test 3"

echo "=== Test 4: Skips non-stable branch (master) ==="
OUT4="${TMP_ROOT}/out4.txt"
(cd "$WORK" && \
  GITHUB_OUTPUT="$OUT4" \
  INPUT_BRANCH="master" \
  INPUT_VERSION="3.3.0" \
  INPUT_PUSH="true" \
  bash "$PUBLISH_SCRIPT")
assert_eq "false" "$(grep '^updated=' "$OUT4" | cut -d= -f2-)" "master skipped"
echo "PASS Test 4"

echo "=== Test 5: YAML syntax validation ==="
python3 - "$REPO_ROOT" <<'PY'
import pathlib, sys, yaml

root = pathlib.Path(sys.argv[1])
for rel in [".github/workflows/publish-chart.yaml", ".github/workflows/pr-helm.yaml"]:
    data = yaml.safe_load((root / rel).read_text(encoding="utf-8"))
    assert isinstance(data, dict), f"{rel} invalid"
    print(f"YAML OK: {rel}")
PY
echo "PASS Test 5"
echo "ALL HELM RELEASE TAG TESTS PASSED"
