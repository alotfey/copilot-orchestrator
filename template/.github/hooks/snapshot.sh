#!/usr/bin/env bash
# Shows what changed since an earlier point, without work that was already uncommitted then.
# It can't tell who made a change: edits the user makes after the snapshot show up too.
#   snapshot.sh               print an ID for the project's current state
#   snapshot.sh <id> [args]   git diff from that ID to now (args: --stat, -- path)
# Covers staged, unstaged and new files, but not git-ignored ones. Uses a temporary index, so nothing gets staged or changed.
# shortcut: new files that aren't ignored are copied into .git until git cleans up; slow if they are huge.
set -euo pipefail

real="$(git rev-parse --git-path index)"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp:?}"' EXIT
if [ -f "$real" ]; then cp "$real" "$tmp/index"; fi

GIT_INDEX_FILE="$tmp/index" git add -A
now="$(GIT_INDEX_FILE="$tmp/index" git write-tree)"

if [ $# -eq 0 ]; then
  echo "$now"
else
  old="$(git rev-parse --verify --quiet "$1^{tree}")" || { echo "Error: unknown snapshot: $1" >&2; exit 1; }
  shift
  git --no-pager diff --no-color --no-ext-diff "$old" "$now" "$@"
fi
