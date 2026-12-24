#!/usr/bin/env bash
# Runs nix on a copy of the flake, see lessons.md. With --previous, the copy
# points at the release that is committed instead of the one being repaired.
#
# usage: nix.sh [--previous] <nix arguments>
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
files=(flake.nix flake.lock package.nix)
copy=${RUNNER_TEMP:-${TMPDIR:-/tmp}}/autofix-flake
previous=false
if [[ ${1:-} == --previous ]]; then
  previous=true
  copy+=-previous
  shift
fi

mkdir -p "$copy"
cp "${files[@]/#/$root/}" "$copy"
cd "$copy"
if [[ $previous == true ]]; then
  # Only the release differs: keep any other change to flake.nix.
  ref=$(git -C "$root" show HEAD:flake.lock | jq -r '.nodes.ladybird.original.ref')
  new=$(jq -r '.nodes.ladybird.original.ref' flake.lock)
  sed -i "s|github:LadybirdBrowser/ladybird/$new|github:LadybirdBrowser/ladybird/$ref|" flake.nix
  git -C "$root" show HEAD:flake.lock > flake.lock
fi
[[ -d .git ]] || git init -q
git add "${files[@]}"

status=0
nix "$@" || status=$?
if [[ ${1:-} == fmt && $previous == false ]]; then
  cp flake.nix package.nix "$root"
fi
exit "$status"
