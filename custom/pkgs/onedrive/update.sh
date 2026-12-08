#!/usr/bin/env bash
set -euo pipefail

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
versions_file="$dir/versions.json"
repo_root="$(cd "$dir/../../.." && pwd)"

fakehash="sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="

# fetchFromGitHub's hash is of the unpacked tree, so there is no flat-file prefetch;
# point it at a placeholder, rebuild, and read the real hash out of the mismatch error.
resolve_hash() {
  local out
  out=$(cd "$repo_root" && nix --extra-experimental-features "nix-command flakes" build --no-link ".#onedrive.src" 2>&1) && {
    echo "expected a hash mismatch (placeholder hash) but the build succeeded" >&2
    return 1
  }
  local hash
  hash=$(printf '%s\n' "$out" | sed -n 's/^ *got: *//p' | tail -1)
  if [[ -z "$hash" ]]; then
    echo "could not determine hash from build output:" >&2
    printf '%s\n' "$out" >&2
    return 1
  fi
  printf '%s' "$hash"
}

jq_set() {
  local field="$1" value="$2"
  local tmp
  tmp=$(mktemp)
  nix shell nixpkgs#jq -c jq --arg v "$value" ".${field} = \$v" "$versions_file" > "$tmp"
  mv "$tmp" "$versions_file"
}

current_version=$(nix shell nixpkgs#jq -c jq -r '.version' "$versions_file")
old_rev=$(nix shell nixpkgs#jq -c jq -r '.rev' "$versions_file")

# Tracks the default branch past the last release (for fixes not yet released), so
# compare against the branch HEAD rather than releases/latest, and use nixpkgs'
# "<last-release>-unstable-<date>" versioning.
default_branch=$(gh api repos/abraunegg/onedrive --jq '.default_branch')
new_rev=$(gh api "repos/abraunegg/onedrive/branches/${default_branch}" --jq '.commit.sha')

if [[ "$new_rev" == "$old_rev" ]]; then
  echo "onedrive already up to date at $current_version ($old_rev)"
  exit 0
fi

new_date=$(gh api "repos/abraunegg/onedrive/commits/${new_rev}" --jq '.commit.committer.date' | cut -dT -f1)
last_release=$(gh api repos/abraunegg/onedrive/releases/latest --jq '.tag_name' | sed 's/^v//')
new_version="${last_release}-unstable-${new_date}"

echo "onedrive: $current_version ($old_rev) -> $new_version ($new_rev)"

jq_set version "$new_version"
jq_set rev "$new_rev"
jq_set hash "$fakehash"
new_hash=$(resolve_hash)
jq_set hash "$new_hash"
echo "hash -> $new_hash"

echo "Written to ${versions_file}"
echo "Updated onedrive $current_version -> $new_version"
