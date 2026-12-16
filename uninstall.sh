#!/usr/bin/env bash
# Removes what install.sh added to a project.
set -euo pipefail
export LC_ALL=C # treat files as bytes, whatever their encoding

FILES=".github/agents/orchestrator-antigravity.agent.md
.github/agents/orchestrator-careful.agent.md
.github/agents/reviewer.agent.md
.github/agents/reviewer-opus.agent.md
.github/hooks/subagent-log.json
.github/hooks/log-subagent.sh
.github/hooks/snapshot.sh"
OLD_WORKER=".github/agents/implementer.agent.md" # until v1.2.5
INSTRUCTIONS=".github/copilot-instructions.md"
MARKER=".github/.copilot-orchestrator"
IGNORES=".github/agent-runs.log
.github/agent-plan.md
.github/agent-review.diff"

usage() {
  cat <<USAGE
Usage: uninstall.sh [--force] [--all] [project-path]

Removes the agents and hooks from project-path (default: current directory).
If you changed any of them since installing, nothing is removed.

  --force   delete agent and hook files even if you changed them
  --all     also delete $INSTRUCTIONS, even if you wrote it yourself
USAGE
}

# --- Shared: the same in install.sh and uninstall.sh, because each must also work alone through curl.
target="" tmp="" stage="" moved="" placed="" made="" finished=0

die() { echo "Error: $*" >&2; exit 1; }
exists() { [ -e "$1" ] || [ -L "$1" ]; }

# One line per file, the same on macOS and Linux. The marker keeps these to spot later edits.
fingerprint() { cksum < "$1/$2" | { read -r sum size _; echo "$2 $sum $size"; }; }

# The marker without Windows line endings, which git or an editor may have added.
marker() { tr -d '\r' < "$target/$MARKER"; }

# Stops on anything in the marker that no version of this installer writes.
check_marker() {
  local other
  other="$(marker | grep -vxF "$IGNORES" | grep -vxE '\.github/(agents|hooks)/[a-z.-]+ [0-9]+ [0-9]+' |
    grep -vxE 'model (worker|reviewer|reviewer-opus) [A-Za-z0-9._:/@+-]+' || true)"
  [ -z "$other" ] || die "$MARKER has content this project didn't write. Nothing was changed."
}

check_gitignore() {
  # shellcheck disable=SC2094 # both only read it
  [ ! -e "$target/.gitignore" ] || tr -d '\0' < "$target/.gitignore" | cmp -s - "$target/.gitignore" ||
    die ".gitignore is not plain text. Git needs it in UTF-8. Nothing was changed."
}

start_staging() {
  # With a trap, bash waits for a running move to finish before the undo starts.
  trap 'exit 1' HUP INT TERM
  for f in .github .github/agents .github/hooks; do
    if [ ! -d "$target/$f" ]; then made="$f $made"; mkdir "$target/$f"; fi
  done
  stage="$(mktemp -d "$target/.github/.copilot-orchestrator-XXXXXX")"
  mkdir -p "$stage/.github/agents" "$stage/.github/hooks" "$stage/old/.github/agents" "$stage/old/.github/hooks"
  if [ -e "$target/.gitignore" ]; then
    cp -p "$target/.gitignore" "$stage/.gitignore"
    cp "$stage/.gitignore" "$stage/before"
  fi
}

# Moves a project file into the staging folder, where the undo can find it.
set_aside() {
  moved="$moved $1"
  if exists "$target/$1"; then mv "$target/$1" "$stage/old/$1"; fi
  if [ "$1" = .gitignore ] && [ -e "$stage/old/$1" ] && ! cmp -s "$stage/old/$1" "$stage/before"; then
    die ".gitignore was edited while this was running. Your version was kept and nothing else changed. Run it again."
  fi
}

put_in_place() {
  placed="$placed $1"
  mv "$stage/$1" "$target/$1"
}

# Runs on every exit. If the work didn't finish, puts everything back.
cleanup() {
  local f failed=0
  trap '' HUP INT TERM
  if [ -n "$tmp" ]; then rm -rf "${tmp:?}"; fi
  if [ -n "$stage" ]; then
    if [ "$finished" -eq 0 ]; then
      for f in $placed; do
        exists "$stage/$f" || rm -f "${target:?}/${f:?}" || failed=1
      done
      for f in $moved; do
        if exists "$stage/old/$f"; then mv -f "$stage/old/$f" "$target/$f" || failed=1; fi
      done
    fi
    if [ "$failed" -eq 1 ]; then
      echo "Error: could not put every file back. The originals are in $stage/old" >&2
      return
    fi
    rm -rf "${stage:?}"
  fi
  for f in $made; do rmdir "$target/$f" 2>/dev/null || true; done
}
trap cleanup EXIT
# --- End of shared block.

main() {
  local all=0 force=0 legacy=0 kept="" remove="" ignore=0 f line

  while [ $# -gt 0 ]; do
    case "$1" in
      --all) all=1 ;;
      --force) force=1 ;;
      --) shift; break ;;
      -h|--help) usage; exit 0 ;;
      -*) usage >&2; die "unknown option: $1" ;;
      *) [ -z "$target" ] || die "give only one project path"; target="$1" ;;
    esac
    shift
  done
  if [ $# -gt 0 ]; then
    [ $# -eq 1 ] && [ -z "$target" ] || die "give only one project path"
    target="$1"
  fi

  target="${target:-.}"
  [ -d "$target" ] || die "project folder not found: $target"
  target="$(cd -- "$target" && pwd -P)"
  cd "$target"
  [ -f "$MARKER" ] || die "no install found in $target ($MARKER is missing). Nothing was removed."

  for f in .github .github/agents .github/hooks .gitignore; do
    [ ! -L "$f" ] || die "$f is a symbolic link, so uninstalling could change files outside the project. Nothing was removed."
  done

  # Check everything first, so a problem stops us before anything is removed.
  for f in . .github .github/agents .github/hooks "$MARKER" .gitignore; do
    [ ! -e "$f" ] || { [ -r "$f" ] && [ -w "$f" ] && { [ ! -d "$f" ] || [ -x "$f" ]; }; } || die "no permission to change $target/$f. Nothing was removed."
  done
  for f in $FILES $OLD_WORKER $INSTRUCTIONS .gitignore; do
    [ ! -d "$f" ] || die "$f is a folder. Nothing was removed."
  done

  check_marker
  check_gitignore

  # Markers from before v1.2.0 have no fingerprints.
  grep -q '^\.github/agents/orchestrator-careful\.agent\.md ' "$MARKER" || legacy=1
  for f in $FILES $OLD_WORKER; do
    [ -e "$f" ] || continue
    # Not every version had these. If the marker doesn't name one, it isn't ours.
    case "$legacy$f" in
      1*/implementer.agent.md) ;; # markers that old name no files, but every version had it
      *) case "$f" in */snapshot.sh|*/reviewer.agent.md|*/reviewer-opus.agent.md|*/implementer.agent.md) marker | grep -F "$f " > /dev/null || continue ;; esac ;;
    esac
    if [ "$force" -eq 1 ] || marker | grep -xF "$(fingerprint "$target" "$f")" > /dev/null; then
      remove="$remove $f"
    else
      kept="$kept  $f
"
    fi
  done

  # All or nothing: the files need each other, so deleting some would break the rest.
  if [ -n "$kept" ]; then
    if [ "$legacy" -eq 1 ]; then
      echo "An older version installed these files and didn't record whether you changed them:"
    else
      echo "You changed these files after installing:"
    fi
    printf '%s' "$kept"
    die "nothing was removed. Copy anything you want to keep, then run uninstall again with --force."
  fi

  # Prepare the new .gitignore, then move files aside. They are only deleted once everything worked.
  start_staging
  for line in $IGNORES; do
    if [ -e "$line" ]; then
      echo "Kept $line and its .gitignore line (written by the agents; delete it if you don't need it)"
    elif [ -f .gitignore ] && marker | grep -xF "$line" > /dev/null; then
      ignore=1
      cp "$stage/.gitignore" "$stage/filter"
      # grep exits 1 when no lines are left, and 2 or more on a real error.
      grep -vxF -e "$line" -e "$line"$'\r' "$stage/filter" > "$stage/.gitignore" || [ $? -eq 1 ] || die "could not read .gitignore"
    fi
  done

  for f in $remove; do set_aside "$f"; done
  if [ "$ignore" -eq 1 ]; then
    set_aside .gitignore
    if [ -s "$stage/.gitignore" ]; then put_in_place .gitignore; fi
  fi
  if [ "$all" -eq 1 ]; then
    set_aside "$INSTRUCTIONS"
  elif [ -e "$INSTRUCTIONS" ]; then
    echo "Kept $INSTRUCTIONS (use --all to delete it)"
  fi
  set_aside "$MARKER"
  finished=1
  made=".github/agents .github/hooks .github" # cleanup removes these if they are empty
  echo "Uninstalled from $target"
}

main "$@"
