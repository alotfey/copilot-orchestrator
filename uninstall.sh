#!/usr/bin/env bash
# Removes what install.sh added to a project.
set -euo pipefail

FILES=".github/agents/orchestrator-antigravity.agent.md
.github/agents/orchestrator-careful.agent.md
.github/agents/implementer.agent.md
.github/hooks/subagent-log.json
.github/hooks/log-subagent.sh"
INSTRUCTIONS=".github/copilot-instructions.md"
MARKER=".github/.copilot-orchestrator"
IGNORES=".github/agent-runs.log
.github/agent-plan.md"

usage() {
  cat <<USAGE
Usage: uninstall.sh [--all] [project-path]

Removes the agents and hooks from project-path (default: current directory).

  --all   also delete $INSTRUCTIONS, even if you wrote it yourself
USAGE
}

die() { echo "Error: $*" >&2; exit 1; }

main() {
  local all=0 target="" f line tmp

  while [ $# -gt 0 ]; do
    case "$1" in
      --all) all=1 ;;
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

  for f in $FILES; do
    rm -f "${target:?}/${f:?}"
  done

  for line in $IGNORES; do
    if [ -e "$line" ]; then
      echo "Kept $line and its .gitignore line (written by the agents; delete it if you don't need it)"
    elif [ -f .gitignore ] && grep -qxF -e "$line" -e "$line"$'\r' "$MARKER"; then
      tmp="$(mktemp)"
      # grep exits 1 when no lines are left, and 2 or more on a real error.
      grep -vxF -e "$line" -e "$line"$'\r' .gitignore > "$tmp" || [ $? -eq 1 ] || die "could not read .gitignore"
      # Write in place, not mv, to keep the file's permissions.
      if [ -s "$tmp" ]; then cat "$tmp" > .gitignore; else rm -f .gitignore; fi
      rm -f "${tmp:?}"
    fi
  done

  if [ "$all" -eq 1 ]; then
    rm -f "${target:?}/${INSTRUCTIONS:?}"
  elif [ -e "$INSTRUCTIONS" ]; then
    echo "Kept $INSTRUCTIONS (use --all to delete it)"
  fi

  rm -f "${target:?}/${MARKER:?}"
  rmdir .github/agents .github/hooks .github 2>/dev/null || true
  echo "Uninstalled from $target"
}

main "$@"
