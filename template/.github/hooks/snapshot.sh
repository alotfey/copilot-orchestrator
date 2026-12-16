#!/usr/bin/env bash
# Shows what changed since an earlier point, without work that was already uncommitted then.
# It can't tell who made a change: edits the user makes after the snapshot show up too.
#   snapshot.sh                      print an ID for the project's current state
#   snapshot.sh <id> [args]          git diff from that ID to now (args: --stat, -- path)
#   snapshot.sh --save <id> [args]   save that diff in a new private file, and print its path, the ID of
#                                    the state it shows, and the lines and bytes of each file in it
# Covers staged, unstaged and new files, but not git-ignored ones. Uses a temporary index, so nothing gets staged or changed.
# shortcut: new files that aren't ignored are copied into .git until git cleans up; slow if they are huge.
# shortcut: saved diffs stay in the system's temp folder until the system cleans it.
set -euo pipefail

save=0
if [ "${1:-}" = --save ]; then
  save=1
  shift
  [ $# -gt 0 ] || { echo "Error: --save needs a snapshot ID" >&2; exit 1; }
fi

real="$(git rev-parse --git-path index)"
tmp="$(mktemp -d)"
saved=""
trap 'rm -rf "${tmp:?}"; if [ -n "$saved" ]; then rm -rf "$saved"; fi' EXIT
if [ -f "$real" ]; then cp "$real" "$tmp/index"; fi

GIT_INDEX_FILE="$tmp/index" git add -A
now="$(GIT_INDEX_FILE="$tmp/index" git write-tree)"

if [ $# -eq 0 ]; then
  echo "$now"
  exit
fi
old="$(git rev-parse --verify --quiet "$1^{tree}")" || { echo "Error: unknown snapshot: $1" >&2; exit 1; }
shift
if [ "$save" -eq 0 ]; then
  git --no-pager diff --no-color --no-ext-diff "$old" "$now" "$@"
  exit
fi

saved="$(mktemp -d)" # new, and only this user can open it
git --no-pager diff --no-color --no-ext-diff "$old" "$now" "$@" > "$saved/review.diff"
if [ ! -s "$saved/review.diff" ]; then
  echo "EMPTY: nothing differs from $old. If you did change something, that ID is too late or git ignores the files."
  exit
fi
index="$(awk '
  function show() { if (name != "") printf "lines %d-%d, %d bytes: %s\n", first, NR - done, bytes, name }
  /^diff --git / { done = 1; show(); name = substr($0, 12); first = NR; bytes = 0 }
  { bytes += length($0) + 1 }
  END { done = 0; show() }' "$saved/review.diff")"
printf 'SAVED: %s\nREVIEWED STATE: %s\n%s\n' "$saved/review.diff" "$now" "$index"
saved=""
