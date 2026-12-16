#!/usr/bin/env bash
# Shows what changed since an earlier point, without work that was already uncommitted then.
# It can't tell who made a change: edits the user makes after the snapshot show up too.
#   snapshot.sh                      print an ID for the project's current state
#   snapshot.sh <id> [args]          git diff from that ID to now (args: --stat, -- path)
#   snapshot.sh --save <id> [args]   save that diff in a new private file, and print its path, the IDs before and
#                                    after, and the lines and bytes of each file (also in <path>.files)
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

top="$(git rev-parse --show-toplevel)"
real="$(git rev-parse --git-path index)"

# Makes a new folder that only this user can open. Never inside the project: it would show up as a change.
private_folder() {
  local base dir
  for base in "${TMPDIR:-/tmp}" /tmp /var/tmp; do
    base="$(cd -- "$base" 2> /dev/null && pwd -P)" || continue
    dir="$base"
    until [ "$dir" -ef "$top" ] || [ "$dir" = / ]; do dir="$(dirname "$dir")"; done
    if [ "$dir" -ef "$top" ]; then continue; fi
    mktemp -d "$base/agent-review.XXXXXX" 2> /dev/null && return
  done
  echo "Error: found no temp folder outside the project. Set TMPDIR to one." >&2
  return 1
}

# The whole project and the real lines, whatever git's settings and attributes say.
changes() { git --no-pager -c diff.relative=false diff --no-color --no-ext-diff --no-textconv "$old" "$now" "$@"; }

tmp="" saved="" f=""
trap 'for f in "$tmp" "$saved"; do if [ -n "$f" ]; then rm -rf "$f"; fi; done' EXIT
tmp="$(private_folder)"
if [ -f "$real" ]; then cp "$real" "$tmp/index"; fi

in_copy() { GIT_INDEX_FILE="$tmp/index" git "$@"; }
# Files that git was told to ignore changes in are changes too.
for flag in --no-assume-unchanged --no-skip-worktree; do
  in_copy -C "$top" ls-files -z | in_copy -C "$top" update-index "$flag" -z --stdin
done
in_copy -c core.sparseCheckout=false add -A
now="$(in_copy write-tree)"

if [ $# -eq 0 ]; then
  echo "$now"
  exit
fi
old="$(git rev-parse --verify --quiet "$1^{tree}")" || { echo "Error: unknown snapshot: $1" >&2; exit 1; }
shift
if [ "$save" -eq 0 ]; then
  changes "$@"
  exit
fi

saved="$(private_folder)"
changes "$@" > "$saved/review.diff"
if [ ! -s "$saved/review.diff" ]; then
  echo "EMPTY: nothing differs from $old. If you did change something, that ID is too late or git ignores the files."
  exit
fi
# LC_ALL=C counts bytes and accepts any encoding.
LC_ALL=C awk -v ids="BEFORE: $old\nSTATE: $now" '
  BEGIN { print ids }
  function show() { if (name != "") printf "lines %d-%d, %d bytes%s: %s\n", first, NR - more, bytes, hidden, name }
  /^diff --git / { more = 1; show(); name = substr($0, 12); first = NR; bytes = 0; hidden = "" }
  /^Binary files .* differ$/ { hidden = ", CONTENT NOT SHOWN" }
  { bytes += length($0) + 1 }
  END { more = 0; show() }' "$saved/review.diff" > "$saved/review.diff.files"
echo "SAVED: $saved/review.diff"
cat "$saved/review.diff.files"
saved=""
