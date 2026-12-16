#!/usr/bin/env bash
# Installs or updates the two-model Copilot CLI agents in a project.
set -euo pipefail

REPO="alotfey/copilot-orchestrator"
FILES=".github/agents/orchestrator-antigravity.agent.md
.github/agents/orchestrator-careful.agent.md
.github/agents/implementer.agent.md
.github/hooks/subagent-log.json
.github/hooks/log-subagent.sh
.github/hooks/snapshot.sh"
INSTRUCTIONS=".github/copilot-instructions.md"
OLD_AGENT=".github/agents/orchestrator.agent.md"
MARKER=".github/.copilot-orchestrator"
IGNORES=".github/agent-runs.log
.github/agent-plan.md"

usage() {
  cat <<USAGE
Usage: install.sh [--force] [--ref <tag-or-branch>] [project-path]

Installs or updates the agents in project-path (default: current directory).
An existing $INSTRUCTIONS is never overwritten.

  --force       replace changed agent and hook files without asking
  --ref <name>  version to download when piped from curl (default: main)
USAGE
}

die() { echo "Error: $*" >&2; exit 1; }

# One line per file, the same on macOS and Linux. The marker keeps these to spot later edits.
fingerprint() { cksum < "$1/$2" | { read -r sum size _; echo "$2 $sum $size"; }; }

tmp=""
cleanup() { if [ -n "$tmp" ]; then rm -rf "${tmp:?}"; fi; }
trap cleanup EXIT

# Everything runs from main so a partly downloaded script does nothing.
main() {
  local force=0 ref="" target="" remote=0 script="${BASH_SOURCE[0]:-}" link root src f line owned answer changes=""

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
    [ ! -e "$target/$f" ] || { [ -d "$target/$f" ] && [ -w "$target/$f" ]; } || die "not a writable folder: $target/$f"
  done
  for f in $FILES $MARKER .gitignore; do
    [ ! -e "$target/$f" ] || { [ -f "$target/$f" ] && [ -w "$target/$f" ]; } || die "not a writable file: $target/$f"
  done

  [ ! -d "$target/$OLD_AGENT" ] || die "$OLD_AGENT is a folder. Move it first."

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
  if [ -e "$target/$OLD_AGENT" ]; then
    changes="$changes  delete  $OLD_AGENT (old version)
"
  fi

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

  mkdir -p "$target/.github/agents" "$target/.github/hooks"
  # Written before the files, so a failed install can still be uninstalled.
  owned="$(grep -xF "$IGNORES" "$target/$MARKER" 2>/dev/null || true)"
  {
    if [ -n "$owned" ]; then echo "$owned"; fi
    for f in $FILES; do fingerprint "$src" "$f"; done
  } > "$target/$MARKER"
  for f in $FILES; do
    cp "$src/$f" "$target/$f" || die "the install did not finish. Fix the problem above and run it again."
  done
  chmod +x "$target/.github/hooks/log-subagent.sh" "$target/.github/hooks/snapshot.sh"
  rm -f "${target:?}/${OLD_AGENT:?}"

  if [ -e "$target/$INSTRUCTIONS" ] || [ -L "$target/$INSTRUCTIONS" ]; then
    echo "Kept your existing $INSTRUCTIONS"
  else
    cp "$src/$INSTRUCTIONS" "$target/$INSTRUCTIONS"
  fi

  for line in $IGNORES; do
    if ! grep -qxF -e "$line" -e "$line"$'\r' "$target/.gitignore" 2>/dev/null; then
      if [ -s "$target/.gitignore" ] && [ -n "$(tail -c 1 "$target/.gitignore")" ]; then
        echo >> "$target/.gitignore"
      fi
      echo "$line" >> "$target/.gitignore"
      # The marker records which lines are ours, so uninstall leaves the user's own.
      echo "$line" >> "$target/$MARKER"
    fi
  done

  cat <<NEXT

Installed in $target

Next steps:
  1. Fill in $INSTRUCTIONS with your real build, test and lint commands.
  2. Start (or restart) Copilot from the project folder:  copilot
  3. Pick the planner model, never Auto:                  /model claude-opus-5.5
  4. Pick a mode:                                         /agent
       orchestrator-antigravity   everyday work, lowest cost
       orchestrator-careful       risky work, every change reviewed
NEXT
}

main "$@"
