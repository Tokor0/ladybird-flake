#!/usr/bin/env bash
# Point the `ladybird` flake input at the newest upstream release (or at the
# tag given as $1) and relock it. Prints the tag; changes nothing if the flake
# is already on it.
#
# Needs: nix, jq, and either gh (authenticated) or curl.
set -euo pipefail
cd "$(dirname "$0")/.."

repo=LadybirdBrowser/ladybird

if [[ $# -ge 1 ]]; then
  tag=$1
elif command -v gh >/dev/null && gh auth status >/dev/null 2>&1; then
  tag=$(gh api "repos/$repo/releases/latest" --jq .tag_name)
else
  tag=$(curl -fsSL "https://api.github.com/repos/$repo/releases/latest" | jq -r .tag_name)
fi

if [[ ! $tag =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "unexpected release tag: '$tag'" >&2
  exit 1
fi

current=$(jq -r .nodes.ladybird.original.ref flake.lock)
if [[ $tag == "$current" ]]; then
  echo "already on $tag" >&2
  echo "$tag"
  exit 0
fi

sed -i -E "s|(url = \"github:$repo/)[^\"]*\"|\1$tag\"|" flake.nix
grep -q "github:$repo/$tag\"" flake.nix || { echo "failed to rewrite flake.nix" >&2; exit 1; }
nix flake update ladybird

echo "updated $current -> $tag" >&2
echo "$tag"
