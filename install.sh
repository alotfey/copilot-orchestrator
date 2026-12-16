#!/usr/bin/env bash
# Installs or updates the two-model Copilot CLI agents in a project.
set -euo pipefail
export LC_ALL=C # treat files as bytes, whatever their encoding

REPO="alotfey/copilot-orchestrator"
FILES=".github/agents/orchestrator-antigravity.agent.md
.github/agents/orchestrator-careful.agent.md
.github/agents/reviewer.agent.md
.github/agents/reviewer-opus.agent.md
.github/hooks/subagent-log.json
.github/hooks/log-subagent.sh
.github/hooks/snapshot.sh"
REVIEWER=".github/agents/reviewer.agent.md"
INSTRUCTIONS=".github/copilot-instructions.md"
OLD_AGENT=".github/agents/orchestrator.agent.md"
OLD_WORKER=".github/agents/implementer.agent.md" # until v1.2.5
MARKER=".github/.copilot-orchestrator"
IGNORES=".github/agent-runs.log
.github/agent-plan.md
.github/agent-review.diff"

usage() {
  cat <<USAGE
Usage: install.sh [--force] [--ref <tag-or-branch>] [project-path]

Installs or updates the agents in project-path (default: current directory).
An existing $INSTRUCTIONS is never overwritten.

  --force       replace changed agent and hook files without asking
  --ref <name>  version to download when piped from curl (default: main)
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
  other="$(marker | grep -vxF "$IGNORES" | grep -vxE '\.github/(agents|hooks)/[a-z.-]+ [0-9]+ [0-9]+' || true)"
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

# Everything runs from main so a partly downloaded script does nothing.
main() {
  local force=0 ref="" remote=0 script="${BASH_SOURCE[0]:-}" link root src f files line answer old changes=""

  while [ $# -gt 0 ]; do
    case "$1" in
      --force) force=1 ;;
      --ref)
        ref="${2:-}"
        case "$ref" in ""|-*|*..*|*[!A-Za-z0-9._/-]*) die "--ref needs a tag or branch name" ;; esac
        shift ;;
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

  # Check everything first, so a problem stops us before any file changes.
  for f in .github .github/agents .github/hooks $FILES $MARKER .gitignore; do
    [ ! -L "$target/$f" ] || die "$f is a symbolic link, so installing could change files outside the project. Replace it with a real file or folder."
  done
  for f in . .github .github/agents .github/hooks; do
    [ ! -e "$target/$f" ] || { [ -d "$target/$f" ] && [ -w "$target/$f" ] && [ -x "$target/$f" ]; } || die "not a writable folder: $target/$f"
  done
  for f in $FILES $MARKER .gitignore; do
    [ ! -e "$target/$f" ] || { [ -f "$target/$f" ] && [ -r "$target/$f" ] && [ -w "$target/$f" ]; } || die "not a readable and writable file: $target/$f"
  done
  [ ! -e "$target/$MARKER" ] || check_marker
  check_gitignore
  # Without our marker, an implementer is the user's own.
  old="$OLD_AGENT"
  if [ -e "$target/$MARKER" ] && ! marker | grep -F "$REVIEWER " > /dev/null; then old="$old $OLD_WORKER"; fi
  for f in $old; do [ ! -d "$target/$f" ] || die "$f is a folder. Move it first."; done

  while [ -L "$script" ]; do
    link="$(readlink "$script")"
    case "$link" in /*) script="$link" ;; *) script="$(dirname "$script")/$link" ;; esac
  done

  # When piped, some bash versions report bash's own path here, so look for the template too.
  if [ -f "$script" ] && [ -d "$(dirname "$script")/template/.github" ]; then
    [ -z "$ref" ] || die "--ref only works when piped from curl. In a clone, run: git checkout $ref"
    root="$(cd "$(dirname "$script")" && pwd -P)"
    [ "$target" != "$root" ] || die "that is the installer's own folder. Pass your project's path: ./install.sh /path/to/project"
  else
    remote=1
    tmp="$(mktemp -d)"
    root="$tmp"
    ref="${ref:-main}"
    echo "Downloading $REPO ($ref)..."
    curl -fsSL "https://github.com/$REPO/archive/$ref.tar.gz" -o "$tmp/repo.tgz" || die "could not download $ref"
    tar -xzf "$tmp/repo.tgz" -C "$tmp" --strip-components=1
  fi
  src="$root/template"

  for f in $FILES $INSTRUCTIONS; do
    [ -f "$src/$f" ] || die "template file missing: $f. To install an older version, use the install.sh from that version too."
  done

  for f in $FILES; do
    if [ -e "$target/$f" ] && ! cmp -s "$src/$f" "$target/$f"; then
      changes="$changes  replace $f
"
    fi
  done
  for f in $old; do
    if exists "$target/$f"; then
      changes="$changes  delete  $f (old version)
"
    fi
  done

  if [ -n "$changes" ] && [ "$force" -eq 0 ]; then
    printf 'These existing files in %s will change:\n%sContinue? [y/N] ' "$target" "$changes"
    answer=""
    if [ "$remote" -eq 1 ]; then
      # stdin is the script itself under curl | bash, so ask the terminal.
      { read -r answer < /dev/tty; } 2>/dev/null || true
    else
      read -r answer || true
    fi
    case "$answer" in
      [yY]|[yY][eE][sS]) ;;
      *) echo; die "nothing was changed. Use --force to replace without asking." ;;
    esac
  fi

  # Build everything in a staging folder, then move it into place, so a failure changes nothing.
  start_staging
  files="$FILES"
  if exists "$target/$INSTRUCTIONS"; then
    echo "Kept your existing $INSTRUCTIONS"
  else
    files="$FILES $INSTRUCTIONS"
  fi
  for f in $files; do
    cp "$src/$f" "$stage/$f" || die "could not copy $f. Nothing was changed."
  done
  chmod +x "$stage/.github/hooks/log-subagent.sh" "$stage/.github/hooks/snapshot.sh"

  # The marker holds the .gitignore lines we added and a fingerprint of each file, for uninstall.
  if [ -e "$target/$MARKER" ]; then marker | grep -xF "$IGNORES" > "$stage/$MARKER" || true; fi
  for f in $FILES; do fingerprint "$stage" "$f" >> "$stage/$MARKER"; done
  for line in $IGNORES; do
    if ! grep -qxF -e "$line" -e "$line"$'\r' "$stage/.gitignore" 2>/dev/null; then
      if [ -s "$stage/.gitignore" ] && [ -n "$(tail -c 1 "$stage/.gitignore")" ]; then
        echo >> "$stage/.gitignore"
      fi
      echo "$line" >> "$stage/.gitignore"
      echo "$line" >> "$stage/$MARKER"
    fi
  done

  for f in $files "$MARKER" .gitignore; do
    if [ "$f" = "$INSTRUCTIONS" ] && exists "$target/$f"; then
      die "$f appeared during the install. Nothing was changed. Run it again."
    fi
    set_aside "$f"
    # You agreed to replace the files in $changes. Any other one that differs now was just edited.
    if [ "$f" != .gitignore ] && [ "$f" != "$MARKER" ] && [ -e "$stage/old/$f" ] && ! cmp -s "$stage/old/$f" "$stage/$f"; then
      case "$changes" in *"replace $f"*) ;; *) die "$f was edited during the install. Your version was kept. Run it again." ;; esac
    fi
    put_in_place "$f"
  done
  for f in $old; do set_aside "$f"; done
  finished=1

  cat <<NEXT

Installed in $target

Next steps:
  1. Fill in $INSTRUCTIONS with your real build, test and lint commands.
  2. Start (or restart) Copilot from the project folder:  copilot
  3. Pick the working model, never Auto:                  /model claude-sonnet-5.5
  4. Pick a mode:                                         /agent
       orchestrator-antigravity   everyday work, lowest cost
       orchestrator-careful       risky work: Sonnet and Opus both review
NEXT
}

main "$@"
