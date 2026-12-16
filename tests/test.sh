#!/usr/bin/env bash
# Tests install.sh and uninstall.sh in a temp folder. Run: tests/test.sh
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd -P)"
work="$(mktemp -d)"
trap 'rm -rf "${work:?}"' EXIT

install() { "$BASH" "$repo/install.sh" "$@"; }
uninstall() { "$BASH" "$repo/uninstall.sh" "$@"; }
fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { echo "ok - $*"; }
refute() { if "$@" > /dev/null 2>&1; then fail "should have failed: $*"; fi; }

p="$work/my project" # the space is deliberate
gh="$p/.github"
mkdir "$p"

install "$p" < /dev/null > "$work/out"
diff -r -x .copilot-orchestrator "$repo/template/.github" "$gh"
[ -x "$gh/hooks/log-subagent.sh" ] || fail "hook is not executable"
[ "$(cat "$p/.gitignore")" = ".github/agent-runs.log
.github/agent-plan.md" ] || fail "wrong .gitignore"
grep -q "Next steps" "$work/out" || fail "no next steps"
ok "fresh install"

echo '{"a": 1}' | (cd "$p" && ./.github/hooks/log-subagent.sh start)
grep -q 'start {"a": 1}' "$gh/agent-runs.log" || fail "hook did not log"
rm "${gh:?}/agent-runs.log"
ok "hook writes the log"

echo mine > "$gh/copilot-instructions.md"
cp "$p/.gitignore" "$work/ignore"
install "$p" < /dev/null > /dev/null
cmp "$work/ignore" "$p/.gitignore"
ok "re-run with no changes does not ask or duplicate .gitignore lines"

echo old > "$gh/agents/implementer.agent.md"
echo old > "$gh/agents/orchestrator.agent.md"
if echo n | install "$p" > /dev/null 2>&1; then fail "answering no should stop"; fi
refute install "$p" < /dev/null
grep -qx old "$gh/agents/implementer.agent.md" || fail "replaced without consent"
[ -e "$gh/agents/orchestrator.agent.md" ] || fail "deleted without consent"
ok "answering no changes nothing"

echo y | install "$p" > /dev/null
cmp "$repo/template/.github/agents/implementer.agent.md" "$gh/agents/implementer.agent.md"
[ ! -e "$gh/agents/orchestrator.agent.md" ] || fail "old agent still there"
echo old > "$gh/hooks/subagent-log.json"
install --force "$p" < /dev/null > /dev/null
cmp "$repo/template/.github/hooks/subagent-log.json" "$gh/hooks/subagent-log.json"
[ "$(cat "$gh/copilot-instructions.md")" = mine ] || fail "instructions overwritten"
ok "update replaces agents and hooks, keeps copilot-instructions.md"

echo mine > "$gh/agents/other.agent.md"
uninstall "$p" > /dev/null
[ "$(cd "$p" && find . -type f | sort)" = "./.github/agents/other.agent.md
./.github/copilot-instructions.md" ] || fail "uninstall left or removed the wrong files"
refute uninstall "$p"
[ -e "$gh/agents/other.agent.md" ] || fail "second uninstall removed files"
ok "uninstall removes only our files, and refuses when not installed"

p="$work/existing"
mkdir "$p"
printf 'node_modules\n.github/agent-plan.md' > "$p/.gitignore" # no final newline
(cd "$p" && install > /dev/null)
[ "$(cat "$p/.gitignore")" = "node_modules
.github/agent-plan.md
.github/agent-runs.log" ] || fail "bad .gitignore merge"
echo log > "$p/.github/agent-runs.log"
cp -R "$p" "$work/with-log"
uninstall "$work/with-log" > /dev/null
grep -qx .github/agent-runs.log "$work/with-log/.gitignore" || fail "log left behind but no longer ignored"
rm "${p:?}/.github/agent-runs.log"
uninstall --all "$p" > /dev/null
[ "$(cat "$p/.gitignore")" = "node_modules
.github/agent-plan.md" ] || fail "uninstall changed the user's own .gitignore lines"
[ ! -e "$p/.github" ] || fail "--all left files"
ok "existing .gitignore is merged and restored, --all removes everything"

refute install "$work/missing"
refute install --nope "$p"
refute install "$repo"
ok "bad arguments are rejected"

# Piped install, with a fake curl that serves this checkout as the GitHub archive.
mkdir "$work/bin" "$work/piped" "$work/copilot-orchestrator-main"
cp -R "$repo/template" "$work/copilot-orchestrator-main/"
tar -czf "$work/repo.tgz" -C "$work" copilot-orchestrator-main
cat > "$work/bin/curl" <<FAKE
#!/bin/sh
while [ "\$1" != -o ]; do shift; done
cp "$work/repo.tgz" "\$2"
FAKE
chmod +x "$work/bin/curl"
(cd "$work" && PATH="$work/bin:$PATH" "$BASH" -s -- "$work/piped" < "$repo/install.sh" > /dev/null)
diff -r -x .copilot-orchestrator "$repo/template/.github" "$work/piped/.github"
ok "curl | bash install"

echo "All tests passed (bash $BASH_VERSION)"
