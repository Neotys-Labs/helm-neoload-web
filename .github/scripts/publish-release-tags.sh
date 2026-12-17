#!/usr/bin/env bash
set -euo pipefail

write_output() {
  local key="$1"
  local value="$2"
  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    printf '%s=%s\n' "$key" "$value" >> "$GITHUB_OUTPUT"
  fi
}

branch="${INPUT_BRANCH:-}"
version="${INPUT_VERSION:-}"
push_tags="${INPUT_PUSH:-true}"
author_name="${INPUT_AUTHOR_NAME:-github-actions[bot]}"
author_email="${INPUT_AUTHOR_EMAIL:-41898282+github-actions[bot]@users.noreply.github.com}"

if [[ -z "$branch" ]]; then
  echo "::error::Input 'branch' is required."
  exit 1
fi

if [[ "$branch" != stable/* ]]; then
  echo "Skipping release tag publication: branch '${branch}' is not a stable/* branch."
  write_output "updated" "false"
  write_output "immutable-tag" ""
  write_output "latest-tag" ""
  write_output "annotation" ""
  exit 0
fi

if [[ -z "$version" ]]; then
  echo "::error::Input 'version' is required."
  exit 1
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "::error::jq is required to build the JSON tag annotation."
  exit 1
fi

branch_sanitized=$(printf '%s' "$branch" | tr '/_.' '-' | tr '[:upper:]' '[:lower:]')
branch_slug="${branch_sanitized#stable-}"

if [[ -z "$branch_slug" || ! "$branch_slug" =~ ^[a-z0-9][a-z0-9-]*$ ]]; then
  echo "::error::Failed to derive a valid branch slug from '${branch}' (got '${branch_slug}')."
  exit 1
fi

if [[ "$branch_slug" == "release" || "$branch_slug" == release-* ]]; then
  echo "::error::Refusing to publish tag 'latest-${branch_slug}': conflicts with reserved 'latest-release' tag."
  exit 1
fi

immutable_tag="${version}"
latest_tag="latest-${branch_slug}"

git config user.name "$author_name"
git config user.email "$author_email"

if [[ "$push_tags" == "true" ]]; then
  git fetch --no-tags origin "refs/tags/${immutable_tag}:refs/tags/${immutable_tag}" 2>/dev/null || true
fi

if git rev-parse --verify -q "refs/tags/${immutable_tag}^{commit}" >/dev/null 2>&1; then
  echo "Immutable tag '${immutable_tag}' already exists; preserving existing tag."
else
  git tag "${immutable_tag}" HEAD
  if [[ "$push_tags" == "true" ]]; then
    git push origin "refs/tags/${immutable_tag}:refs/tags/${immutable_tag}"
  fi
  echo "Created immutable tag '${immutable_tag}' -> $(git rev-parse HEAD)"
fi

release_commit_sha=$(git rev-parse --verify "refs/tags/${immutable_tag}^{commit}")
baseline_commit_sha="${release_commit_sha}"

annotation=$(jq -cn \
  --arg branch "$branch" \
  --arg version "$version" \
  --arg tag "$immutable_tag" \
  --arg baselineCommitSha "$baseline_commit_sha" \
  '{branch: $branch, version: $version, tag: $tag, baselineCommitSha: $baselineCommitSha}')

git tag -a -f "$latest_tag" "$release_commit_sha" -m "$annotation"

if [[ "$push_tags" == "true" ]]; then
  git push origin "refs/tags/${latest_tag}:refs/tags/${latest_tag}" --force
fi

echo "Published annotated tag '${latest_tag}' -> ${release_commit_sha}"
echo "Annotation: ${annotation}"

write_output "updated" "true"
write_output "immutable-tag" "$immutable_tag"
write_output "latest-tag" "$latest_tag"
write_output "annotation" "$annotation"
