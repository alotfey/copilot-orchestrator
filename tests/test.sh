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

# The response quotes another agentName; only the real one may be logged.
printf '{"sessionId":"s",\r\n"agentName": "implementer","response":"\\"agentName\\":\\"fake\\" private text"}' > "$work/event"
(cd "$p" && ./.github/hooks/log-subagent.sh stop < "$work/event" && echo '{}' | ./.github/hooks/log-subagent.sh start)
[ "$(cut -d ' ' -f 3- "$gh/agent-runs.log")" = "stop  implementer
start unknown" ] || fail "wrong log: $(cat "$gh/agent-runs.log")"
printf '{\n\t"agentName":\n\t\t"implementer"\n}' | (cd "$p" && ./.github/hooks/log-subagent.sh stop)
printf '{"agentName":"impl' | (cd "$p" && ./.github/hooks/log-subagent.sh stop)
[ "$(tail -n 2 "$gh/agent-runs.log" | cut -d ' ' -f 3-)" = "stop  implementer
stop  unknown" ] || fail "wrong log for split or broken JSON"
rm "${gh:?}/agent-runs.log"
ok "hook logs the agent name and nothing else"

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

echo Yes | install "$p" > /dev/null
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

p="$work/crlf"
mkdir "$p"
printf 'node_modules\r\n\r\n\r\n' > "$p/.gitignore"
cp "$p/.gitignore" "$work/ignore"
chmod 640 "$p/.gitignore"
install "$p" > /dev/null
awk '{ sub(/\r$/, ""); printf "%s\r\n", $0 }' "$p/.gitignore" > "$work/crlf-ignore" # as an editor would
cat "$work/crlf-ignore" > "$p/.gitignore"
uninstall "$p" > /dev/null
cmp "$work/ignore" "$p/.gitignore"
case "$(ls -l "$p/.gitignore")" in -rw-r-----*) ;; *) fail "uninstall changed .gitignore permissions" ;; esac
ok "uninstall restores a CRLF .gitignore with trailing blank lines"

mkdir "$work/-dash" "$work/linked"
(cd "$work" && install -- -dash > /dev/null && uninstall --all -- -dash > /dev/null)
refute install -- "$p" "$p"
ln -s "$repo/install.sh" "$work/link.sh"
"$BASH" "$work/link.sh" "$work/linked" > "$work/out"
if grep -q Downloading "$work/out"; then fail "symlinked installer ignored its own clone"; fi
ok "-- and symlinked installer work"

p="$work/edited"
mkdir "$p"
install "$p" > /dev/null
install --force "$p" > /dev/null # an update must not forget which .gitignore lines are ours
echo "my tuning" >> "$p/.github/agents/implementer.agent.md"
cp -R "$p" "$work/before"
refute uninstall --all "$p"
diff -r "$work/before" "$p" || fail "uninstall removed files although one was edited"
{ uninstall "$p" 2>&1 || true; } | grep -x '  .github/agents/implementer.agent.md' > /dev/null || fail "uninstall did not list the edited file"
uninstall --force --all "$p" > /dev/null
[ -z "$(ls -A "$p")" ] || fail "--force left files"
ok "uninstall removes nothing if a file was edited, unless --force"

# Before v1.2.0 the marker had only .gitignore lines, and there was no snapshot.sh.
p="$work/legacy"
mkdir "$p"
install "$p" > /dev/null
grep '^[^ ]*$' "$p/.github/.copilot-orchestrator" > "$work/marker"
cat "$work/marker" > "$p/.github/.copilot-orchestrator"
echo mine > "$p/.github/hooks/snapshot.sh"
if uninstall "$p" > "$work/out" 2>&1; then fail "older install should need --force"; fi
grep -q "older version" "$work/out" || fail "no message about the older version"
[ -e "$p/.github/agents/implementer.agent.md" ] || fail "deleted files it could not check"
cp -R "$p" "$work/legacy-update"
uninstall --force --all "$p" > /dev/null
[ "$(cd "$p" && find . -type f)" = ./.github/hooks/snapshot.sh ] || fail "legacy --force removed the wrong files"
install --force "$work/legacy-update" > /dev/null
uninstall --all "$work/legacy-update" > /dev/null
[ -z "$(ls -A "$work/legacy-update")" ] || fail "legacy update left files"
ok "installs from older versions update and uninstall"

mkdir -p "$work/outside" "$work/ln1" "$work/ln2/.github/agents" "$work/ln3/.github" "$work/ro/.github/hooks" "$work/odd"
ln -s "$work/outside" "$work/ln1/.github"
echo shared > "$work/shared"
ln -s "$work/shared" "$work/ln2/.github/agents/implementer.agent.md"
chmod 555 "$work/ro/.github/hooks"
echo file > "$work/odd/.github"
mkdir -p "$work/oldfolder/.github/agents/orchestrator.agent.md"
for p in ln1 ln2 ro odd oldfolder; do refute install --force "$work/$p"; done
chmod 755 "$work/ro/.github/hooks"
[ -z "$(ls -A "$work/outside")" ] || fail "wrote outside the project"
grep -qx shared "$work/shared" || fail "wrote through a symlink"
[ -z "$(find "$work/ro" "$work/oldfolder" -type f)" ] || fail "stopped half way"
ln -s ../AGENTS.md "$work/ln3/.github/copilot-instructions.md" # never written to, so a link is fine
install "$work/ln3" > /dev/null
[ ! -e "$work/ln3/AGENTS.md" ] || fail "wrote through the instructions link"
mv "$work/ln3/.github" "$work/moved"
ln -s "$work/moved" "$work/ln3/.github"
refute uninstall --force "$work/ln3"
[ -e "$work/moved/agents/implementer.agent.md" ] || fail "uninstall deleted files outside the project"
ok "symlinks and read-only folders stop before any change"

# Copies that fail after writing part of a file, with a fake cp.
mkdir "$work/badbin" "$work/mine"
cat > "$work/badbin/cp" <<'FAKE'
#!/bin/sh
case "$2" in *"$FAIL_ON") head -c 16 "$1" > "$2"; exit 1 ;; esac
exec /bin/cp "$@"
FAKE
chmod +x "$work/badbin/cp"
bad_install() { PATH="$work/badbin:$PATH" FAIL_ON="$bad" "$BASH" "$repo/install.sh" --force "$@"; }
mkdir -p "$work/mine/.github/agents"
cp "$repo/template/.github/agents/implementer.agent.md" "$work/mine/.github/agents/"
printf 'node_modules' > "$work/mine/.gitignore"
mkdir "$work/older"
install "$work/older" > /dev/null
echo old > "$work/older/.github/agents/orchestrator-careful.agent.md"
echo old > "$work/older/.github/agents/orchestrator.agent.md"
for bad in orchestrator-antigravity.agent.md implementer.agent.md copilot-instructions.md; do
  mkdir "$work/fresh"
  refute bad_install "$work/fresh"
  [ -z "$(ls -A "$work/fresh")" ] || fail "failed install left files ($bad)"
  install "$work/fresh" > /dev/null
  diff -r -x .copilot-orchestrator "$repo/template/.github" "$work/fresh/.github"
  rm -rf "${work:?}/fresh"
  for p in mine older; do
    if [ "$p $bad" = "older copilot-instructions.md" ]; then continue; fi # already there, so never copied
    rm -rf "${work:?}/before"
    cp -R "$work/$p" "$work/before"
    refute bad_install "$work/$p"
    diff -r "$work/before" "$work/$p" || fail "failed install changed the project ($p, $bad)"
  done
done
refute uninstall "$work/mine" # never installed, so there is nothing to remove
[ -e "$work/mine/.github/agents/implementer.agent.md" ] || fail "uninstall deleted a file that was there first"
ok "a failed install changes nothing"

p="$work/locked"
mkdir "$p"
echo node_modules > "$p/.gitignore"
install "$p" > /dev/null
rm -rf "${work:?}/before"
cp -R "$p" "$work/before"
for f in .github .github/agents .github/hooks .gitignore; do
  chmod u-w "$p/$f"
  refute uninstall --force --all "$p"
  chmod u+w "$p/$f"
  diff -r "$work/before" "$p" || fail "uninstall stopped half way ($f read-only)"
done
ok "uninstall removes nothing if something is read-only"

p="$work/snap"
snap="$repo/template/.github/hooks/snapshot.sh"
mkdir -p "$p/sub"
cd "$p"
refute "$snap"
git init -q
refute "$snap" 1234567
"$snap" > /dev/null # no commits and no index yet
printf 'a\nb\nc\nd\ne\nf\ng\nh\n' > code
echo gone > gone
git add .
git -c user.name=t -c user.email=t -c commit.gpgsign=false commit -qm first
printf 'USER\nb\nc\nd\ne\nf\ng\nh\n' > code
echo x > user-new
echo x > "user staged"
git add "user staged"
index="$(cksum < .git/index)"
id="$(cd sub && "$snap")"
[ -z "$("$snap" "$id")" ] || fail "snapshot differs with no changes"
printf 'USER\nb\nc\nd\ne\nf\ng\nAGENT\n' > code
echo x > agent-new
rm gone
[ "$("$snap" "$id" --name-status)" = "A	agent-new
M	code
D	gone" ] || fail "snapshot lists the wrong files: $("$snap" "$id" --name-status)"
[ "$("$snap" "$id" -- code | grep '^[-+][^-+]')" = "-h
+AGENT" ] || fail "snapshot mixed in the user's edit"
[ "$index" = "$(cksum < .git/index)" ] || fail "snapshot changed the index"
cd "$work"
ok "snapshot shows only changes made after it"

refute install "$work/missing"
refute install --ref
refute install --ref v1.0.0 "$p"
refute uninstall -- "$p" "$p"
refute install --nope "$p"
refute install "$repo"
ok "bad arguments are rejected"

# Piped install, with a fake curl that serves this checkout as the GitHub archive.
mkdir "$work/bin" "$work/piped" "$work/copilot-orchestrator-main"
cp -R "$repo/template" "$work/copilot-orchestrator-main/"
tar -czf "$work/repo.tgz" -C "$work" copilot-orchestrator-main
cat > "$work/bin/curl" <<FAKE
#!/bin/sh
echo "\$*" > "$work/curl-args"
while [ "\$1" != -o ]; do shift; done
cp "$work/repo.tgz" "\$2"
FAKE
chmod +x "$work/bin/curl"
(cd "$work" && PATH="$work/bin:$PATH" "$BASH" -s -- "$work/piped" < "$repo/install.sh" > /dev/null)
diff -r -x .copilot-orchestrator "$repo/template/.github" "$work/piped/.github"
grep -q '/archive/main\.tar\.gz ' "$work/curl-args" || fail "did not download main"
(cd "$work" && PATH="$work/bin:$PATH" "$BASH" -s -- --ref v9.9.9 "$work/piped" < "$repo/install.sh" > /dev/null)
grep -q '/archive/v9\.9\.9\.tar\.gz ' "$work/curl-args" || fail "--ref was ignored"
ok "curl | bash install, with and without --ref"

echo "All tests passed (bash $BASH_VERSION)"
