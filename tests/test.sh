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

# Never start the real Copilot. This one answers like it, with the models in $work/models.
mkdir "$work/copilot"
cat > "$work/copilot/copilot" <<FAKE
#!/bin/sh
echo run >> "$work/copilot-runs"
[ "\$(cat "$work/models")" != signed-out ] || exit 1
[ "\$(cat "$work/models")" != hang ] || exec /bin/sleep 60
read -r first
read -r second
printf '%s\n' "\$first" "\$second" > "$work/copilot-asked"
echo '{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":1}}'
echo '{"jsonrpc":"2.0","method":"session/update","params":{"id":2,"text":"\\"id\\":2, \\"modelId\\":\\"fake\\""}}'
echo 'not JSON'
printf '{"jsonrpc":"2.0","id":2,"result":{"models":{"availableModels":[{"modelId":"auto","name":"Auto","description":"x"}'
cat "$work/models"
echo '],"currentModelId":"not-a-choice"}}}'
cat > /dev/null # until the installer closes the connection
FAKE
chmod +x "$work/copilot/copilot"
echo signed-out > "$work/models"
: > "$work/copilot-runs"
PATH="$work/copilot:$PATH"

shared() { sed -n '/^# --- Shared/,/^# --- End/p' "$repo/$1"; }
[ -n "$(shared install.sh)" ] && [ "$(shared install.sh)" = "$(shared uninstall.sh)" ] || fail "the shared blocks differ"
ok "install.sh and uninstall.sh share the same undo code"

p="$work/my project" # the space is deliberate
gh="$p/.github"
mkdir "$p"

install "$p" < /dev/null > "$work/out"
diff -r -x .copilot-orchestrator "$repo/template/.github" "$gh"
[ -x "$gh/hooks/log-subagent.sh" ] || fail "hook is not executable"
[ "$(cat "$p/.gitignore")" = ".github/agent-runs.log
.github/agent-plan.md
.github/agent-review.diff" ] || fail "wrong .gitignore"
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
mkdir "$p/sub"
echo '{"agentName":"implementer"}' | (cd "$p/sub" && ../.github/hooks/log-subagent.sh start)
[ -s "$gh/agent-runs.log" ] && [ ! -e "$p/sub/.github" ] || fail "hook logged to the wrong folder"
rm -r "${gh:?}/agent-runs.log" "${p:?}/sub"
ok "hook logs the agent name and nothing else"

echo mine > "$gh/copilot-instructions.md"
cp "$p/.gitignore" "$work/ignore"
install "$p" < /dev/null > /dev/null
cmp "$work/ignore" "$p/.gitignore"
ok "re-run with no changes does not ask or duplicate .gitignore lines"

echo old > "$gh/agents/reviewer.agent.md"
echo old > "$gh/agents/orchestrator.agent.md"
if echo n | install "$p" > /dev/null 2>&1; then fail "answering no should stop"; fi
refute install "$p" < /dev/null
grep -qx old "$gh/agents/reviewer.agent.md" || fail "replaced without consent"
[ -e "$gh/agents/orchestrator.agent.md" ] || fail "deleted without consent"
ok "answering no changes nothing"

echo Yes | install "$p" > /dev/null
cmp "$repo/template/.github/agents/reviewer.agent.md" "$gh/agents/reviewer.agent.md"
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
.github/agent-runs.log
.github/agent-review.diff" ] || fail "bad .gitignore merge"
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
echo "my tuning" >> "$p/.github/agents/reviewer.agent.md"
cp -R "$p" "$work/before"
refute uninstall --all "$p"
diff -r "$work/before" "$p" || fail "uninstall removed files although one was edited"
{ uninstall "$p" 2>&1 || true; } | grep -x '  .github/agents/reviewer.agent.md' > /dev/null || fail "uninstall did not list the edited file"
uninstall --force --all "$p" > /dev/null
[ -z "$(ls -A "$p")" ] || fail "--force left files"
ok "uninstall removes nothing if a file was edited, unless --force"

# Git or an editor can give the marker Windows line endings.
p="$work/crlf-marker"
mkdir "$p"
echo node_modules > "$p/.gitignore"
install "$p" > /dev/null
awk '{ printf "%s\r\n", $0 }' "$p/.github/.copilot-orchestrator" > "$work/marker"
cat "$work/marker" > "$p/.github/.copilot-orchestrator"
cp -R "$p" "$work/crlf-marker-update"
install "$work/crlf-marker-update" < /dev/null > /dev/null
for p in "$work/crlf-marker" "$work/crlf-marker-update"; do
  uninstall --all "$p" > /dev/null
  [ "$(ls -A "$p")" = .gitignore ] && [ "$(cat "$p/.gitignore")" = node_modules ] || fail "CRLF marker: wrong files left in $p"
done
ok "a marker with Windows line endings still works"

# Before v1.2.0 the marker had only .gitignore lines. Until v1.2.5 there was an implementer and no reviewers.
p="$work/legacy"
mkdir "$p"
install "$p" > /dev/null
rm "${p:?}/.github/agents/reviewer.agent.md" "${p:?}/.github/agents/reviewer-opus.agent.md"
echo "v1.2.5 worker" > "$p/.github/agents/implementer.agent.md"
cp -R "$p" "$work/v125"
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
ok "installs from before v1.2.0 update and uninstall"

p="$work/v125"
grep -v reviewer "$p/.github/.copilot-orchestrator" > "$work/marker"
(cd "$p" && cksum < .github/agents/implementer.agent.md) | { read -r sum size; echo ".github/agents/implementer.agent.md $sum $size"; } >> "$work/marker"
cat "$work/marker" > "$p/.github/.copilot-orchestrator"
cp -R "$p" "$work/v125-update"
cp -R "$p" "$work/v125-own"
uninstall --all "$p" > /dev/null
[ -z "$(ls -A "$p")" ] || fail "uninstalling v1.2.5 left files"
refute install "$work/v125-update" < /dev/null # asks before deleting the old worker
echo y | install "$work/v125-update" > "$work/out"
grep -q "delete  .github/agents/implementer.agent.md" "$work/out" || fail "did not list the old worker"
[ ! -e "$work/v125-update/.github/agents/implementer.agent.md" ] || fail "update left the old worker"
uninstall --all "$work/v125-update" > /dev/null
[ -z "$(ls -A "$work/v125-update")" ] || fail "v1.2.5 update left files"
ok "v1.2.5 updates and uninstalls, with its implementer"

# Agents the user wrote, which the marker doesn't name.
echo mine > "$work/v125-own/.github/agents/reviewer.agent.md"
uninstall --force --all "$work/v125-own" > /dev/null
[ "$(cd "$work/v125-own" && find . -type f)" = ./.github/agents/reviewer.agent.md ] || fail "deleted the user's own reviewer"
p="$work/own-implementer"
mkdir -p "$p/.github/agents"
echo mine > "$p/.github/agents/implementer.agent.md"
install "$p" < /dev/null > /dev/null
install "$p" < /dev/null > /dev/null
uninstall --force --all "$p" > /dev/null
[ "$(cd "$p" && find . -type f)" = ./.github/agents/implementer.agent.md ] || fail "deleted the user's own implementer"
ok "a reviewer or implementer the user wrote is kept"

mkdir -p "$work/outside" "$work/ln1" "$work/ln2/.github/agents" "$work/ln3/.github" "$work/ro/.github/hooks" "$work/odd"
ln -s "$work/outside" "$work/ln1/.github"
echo shared > "$work/shared"
ln -s "$work/shared" "$work/ln2/.github/agents/reviewer.agent.md"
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
[ -e "$work/moved/agents/reviewer.agent.md" ] || fail "uninstall deleted files outside the project"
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
cp "$repo/template/.github/agents/reviewer.agent.md" "$work/mine/.github/agents/"
printf 'node_modules' > "$work/mine/.gitignore"
mkdir "$work/older"
install "$work/older" > /dev/null
echo old > "$work/older/.github/agents/orchestrator-careful.agent.md"
echo old > "$work/older/.github/agents/orchestrator.agent.md"
for bad in orchestrator-antigravity.agent.md reviewer.agent.md copilot-instructions.md; do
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
[ -e "$work/mine/.github/agents/reviewer.agent.md" ] || fail "uninstall deleted a file that was there first"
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
chmod 600 "$p/.github/hooks" # writable, but its files can't be reached
refute uninstall "$p"
chmod 755 "$p/.github/hooks"
chmod 200 "$p/.gitignore"
refute uninstall "$p"
chmod 644 "$p/.gitignore"
diff -r "$work/before" "$p" || fail "uninstall stopped half way"
ok "uninstall removes nothing if something can't be read or changed"

# Every move fails or is interrupted in turn. The project must look the same afterwards.
mkdir "$work/mvbin"
cat > "$work/mvbin/mv" <<'FAKE'
#!/bin/sh
n=$(($(cat "$COUNT") + 1))
echo "$n" > "$COUNT"
if [ "$n" -eq "$FAIL_AT" ]; then
  [ "$HOW" != fail ] || exit 1
  kill -s "$HOW" "$PPID"
fi
exec /bin/mv "$@"
FAKE
chmod +x "$work/mvbin/mv"
list() { (cd "$1" && find . -exec ls -ld {} + | awk '{ print $1, $NF }' | sort); }
mkdir -p "$work/from-fresh/.github/hooks" "$work/from-install"
printf 'mine/\n\n' > "$work/from-fresh/.gitignore"
chmod 600 "$work/from-fresh/.gitignore"
install "$work/from-install" > /dev/null
echo "model reviewer other-model" >> "$work/from-install/.github/.copilot-orchestrator"
cp -R "$work/from-install" "$work/from-upgrade"
echo old > "$work/from-upgrade/.github/agents/reviewer.agent.md"
echo old > "$work/from-upgrade/.github/agents/orchestrator.agent.md"
p="$work/undo"
count=0
hows=fail
for how in INT TERM HUP; do
  # Bash can't catch a signal that the program running these tests ignores, as nohup does with HUP.
  # shellcheck disable=SC2016 # for the inner bash
  if "$BASH" -c 'trap "exit 0" "$1"; kill -s "$1" $$; exit 1' _ "$how"; then hows="$hows $how"; else echo "skipped - $how is ignored here"; fi
done
for from in fresh upgrade install; do
  case "$from" in install) cmd="uninstall.sh --force --all" ;; *) cmd="install.sh --force" ;; esac
  for how in $hows; do
    at=1
    while :; do
      rm -rf "${p:?}"
      cp -Rp "$work/from-$from" "$p"
      echo 0 > "$work/count"
      # shellcheck disable=SC2086 # $cmd is a script name and its options
      if PATH="$work/mvbin:$PATH" COUNT="$work/count" FAIL_AT=$at HOW=$how "$BASH" "$repo/"$cmd "$p" > /dev/null 2>&1; then break; fi
      diff -r "$work/from-$from" "$p" || fail "not undone: $from, $how at move $at"
      [ "$(list "$work/from-$from")" = "$(list "$p")" ] || fail "permissions changed: $from, $how at move $at"
      at=$((at + 1))
      count=$((count + 1))
    done
    [ "$at" -gt 7 ] || fail "only $((at - 1)) moves tested: $from, $how"
  done
done
ok "installs, upgrades and uninstalls are undone after a failure ($count cases)"

# Someone edits a file while the installer is moving files.
cat > "$work/mvbin/mv" <<'FAKE'
#!/bin/sh
if [ ! -e "$ONCE" ]; then
  : > "$ONCE"
  echo "my edit" >> "$EDIT"
fi
exec /bin/mv "$@"
FAKE
for f in .gitignore .github/copilot-instructions.md .github/agents/reviewer.agent.md .github/hooks/snapshot.sh; do
  rm -rf "${p:?}" "${work:?}/once"
  mkdir "$p"
  echo mine > "$p/.gitignore"
  case "$f" in */agents/*|*/hooks/*) install "$p" > /dev/null ;; esac
  if PATH="$work/mvbin:$PATH" ONCE="$work/once" EDIT="$p/$f" "$BASH" "$repo/install.sh" "$p" > "$work/out" 2>&1; then fail "install ignored an edit to $f"; fi
  [ "$(tail -n 1 "$p/$f")" = "my edit" ] || fail "lost an edit to $f"
done
ok "edits made during an install are kept"

p="$work/bytes"
for kind in utf16le utf16be nul; do
  rm -rf "${p:?}"
  mkdir "$p"
  case "$kind" in
    utf16le) printf '\377\376m\000y\000/\000\n\000' ;;
    utf16be) printf '\376\377\000m\000y\000/\000\n' ;;
    nul) printf 'my/\n\000\nother/\n' ;;
  esac > "$work/ignore"
  install "$p" > /dev/null
  cat "$work/ignore" > "$p/.gitignore"
  refute uninstall --force --all "$p"
  cmp "$work/ignore" "$p/.gitignore"
  [ -e "$p/.github/agents/reviewer.agent.md" ] || fail "uninstall removed files before refusing"
  rm -rf "${p:?}/.github"
  refute install "$p"
  cmp "$work/ignore" "$p/.gitignore"
  [ ! -e "$p/.github" ] || fail "install changed the project before refusing"
done
rm -rf "${p:?}"
mkdir "$p"
printf '# caf\351 \303\251 \331\205\nmy/\n' > "$work/ignore" # Latin-1 and UTF-8 letters
cp "$work/ignore" "$p/.gitignore"
install "$p" > /dev/null
uninstall --all "$p" > /dev/null
cmp "$work/ignore" "$p/.gitignore"
ok ".gitignore is kept byte for byte, and refused if it is not text"

p="$work/notes"
mkdir "$p"
install "$p" > /dev/null
for text in "my own notes" "model worker a|b" "model other x" "model worker" ".github/agents/reviewer.agent.md not-a-number 1" "../../outside 1 2"; do
  echo "$text" >> "$p/.github/.copilot-orchestrator"
  rm -rf "${work:?}/before"
  cp -R "$p" "$work/before"
  refute install --force "$p"
  refute uninstall --force --all "$p"
  diff -r "$work/before" "$p" || fail "changed a project with an unknown marker"
  sed '$d' "$work/before/.github/.copilot-orchestrator" > "$p/.github/.copilot-orchestrator"
done
: > "$p/.github/.copilot-orchestrator" # what older versions wrote if .gitignore already had the lines
install "$p" > /dev/null
ok "a marker with unknown content is left alone"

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
before="$("$snap" "$id" --stat -- code)"
reviewed="$("$snap")"
printf 'USER\nb\nc\nd\ne\nf\ng\nOTHER\n' > code # as a formatter or test might, after the review
[ "$before" = "$("$snap" "$id" --stat -- code)" ] || fail "the test needs a change that --stat can't show"
[ "$("$snap" "$reviewed" | grep '^[-+][^-+]')" = "-AGENT
+OTHER" ] || fail "snapshot missed a change made after the review"
[ "$index" = "$(cksum < .git/index)" ] || fail "snapshot changed the index"

# Saving a diff for the reviewers. TMPDIR shows whether anything is left behind.
mkdir "$work/tmp"
save() { TMPDIR="$work/tmp" "$snap" --save "$@"; }
saved() { sed -n 's/^SAVED: //p' "$work/out"; }
echo precious > "$work/precious"
mkdir -p .github
ln -s "$work/precious" .github/agent-review.diff # where versions before v1.5.0 wrote
list_before="$(git status --porcelain)"
for bad in 1234567 "" "$id^"; do refute save "$bad"; done
refute "$snap" --save
[ -z "$(ls -A "$work/tmp")" ] || fail "a failed save left a file"
save "$(save "$id" | sed -n 's/^STATE: //p')" > "$work/out"
[ "$(find "$work/tmp" -type f | wc -l | tr -d ' ')" = 2 ] || fail "a save leaves more than the diff and its list, or doesn't use TMPDIR"
save "$id" -W > "$work/out"
diff "$(saved)" <("$snap" "$id" -W) || fail "saved the wrong diff"
case "$(ls -ld "$(dirname "$(saved)")")" in drwx------*) ;; *) fail "other users can open the saved diff" ;; esac
first="$(saved)"
save "$id" -W > "$work/out"
[ "$first" != "$(saved)" ] && [ -s "$first" ] || fail "reused an older file"
state="$(sed -n 's/^STATE: //p' "$work/out")"
echo later > later-fix
save "$state" > "$work/out"
[ "$(grep '^lines ' "$work/out" | sed 's/.*bytes: //')" = "a/later-fix b/later-fix" ] || fail "a follow-up shows more than the fix: $(cat "$work/out")"
rm later-fix
save "$state" > "$work/out"
grep -q '^EMPTY: ' "$work/out" && [ -z "$(saved)" ] || fail "an empty diff was not reported"
echo secret > ignored-file
echo ignored-file >> .git/info/exclude
save "$state" > "$work/out"
grep -q '^EMPTY: ' "$work/out" || fail "an ignored file showed up"
{ printf '{"a":"'; head -c 300000 /dev/zero | tr '\0' x; printf '"}\n'; } > data.min.json
echo small > "z file"
save "$state" > "$work/out"
[ "$(wc -c < "$work/out")" -lt 1000 ] || fail "the list of files holds their content"
[ "$(grep -v '^SAVED: ' "$work/out")" = "$(cat "$(saved).files")" ] || fail "the list next to the diff is missing or different"
big="$(sed -n 's/^lines \([0-9]*\)-\([0-9]*\), 3[0-9]* bytes: a.data.min.json .*/\1,\2/p' "$work/out")"
last="$(sed -n 's/^lines \([0-9]*\)-\([0-9]*\), .*z file.*/\1,\2/p' "$work/out")"
[ -n "$big" ] && [ "$(sed -n "${last}p" "$(saved)" | grep -c '^+small$')" = 1 ] || fail "wrong line numbers: $(cat "$work/out")"
[ "$(sed -n "${last}p" "$(saved)" | wc -c)" -lt 1000 ] || fail "the line numbers of a small file include a large one"
printf '#!/bin/sh\nexit 1\n' > "$work/tmp/mktemp"
chmod +x "$work/tmp/mktemp"
if PATH="$work/tmp:$PATH" "$snap" --save "$state" > "$work/out" 2>&1; then fail "saved without a temp folder"; fi
grep -q SAVED "$work/out" && fail "claimed to save without a temp folder"
[ "$(cat "$work/precious")" = precious ] || fail "wrote through a link"
rm data.min.json "z file"
[ "$list_before" = "$(git status --porcelain)" ] || fail "saving a diff changed or staged files"
[ "$index" = "$(cksum < .git/index)" ] || fail "saving a diff changed the index"
cd "$work"
ok "snapshot shows only changes made after it, and saves them in a new private file"

# Settings and places that used to hide changes or leak the saved diff into the project.
p="$work/snap2"
mkdir -p "$p/api" "$p/tmp"
cd "$p"
git init -q
echo a > api/code.txt
echo b > config.txt
echo c > logo.txt
git add .
git -c user.name=t -c user.email=t -c commit.gpgsign=false commit -qm first
index="$(cksum < .git/index)"
git config diff.relative true
names() { sed -n 's/^lines .*: a.\(.*\) b.*/\1/p' "$work/out" | tr '\n' ' '; }
cd api
id="$("$snap")"
echo root >> ../config.txt
save "$id" -W > "$work/out"
[ "$(names)" = "config.txt " ] || fail "a change outside the current folder is missing: $(cat "$work/out")"
state="$(sed -n 's/^STATE: //p' "$work/out")"
echo code >> code.txt
save "$id" > "$work/out"
[ "$(names)" = "api/code.txt config.txt " ] || fail "a mixed change is incomplete: $(cat "$work/out")"
save "$state" > "$work/out"
[ "$(names)" = "api/code.txt " ] || fail "wrong follow-up from a subfolder: $(cat "$work/out")"
# Comparing with a state saved after the fix hides the fix, so the agents must keep the reviewed one.
save "$("$snap")" | grep -q '^EMPTY: ' || fail "a state compared with itself should be empty"
save "$id" -- code.txt > "$work/out"
[ "$(names)" = "api/code.txt " ] || fail "a path filter was ignored: $(cat "$work/out")"
cd ..
ln -s "$p/tmp" "$work/link-into-project"
status="$(git status --porcelain)"
for dir in "$p/tmp" "$work/link-into-project" "$p" "$work/not-there"; do
  id="$(TMPDIR="$dir" "$snap")"
  TMPDIR="$dir" "$snap" --save "$id" | grep -q '^EMPTY: ' || fail "saw its own files as a change (TMPDIR=$dir)"
  echo edit >> config.txt
  for _ in 1 2; do
    TMPDIR="$dir" "$snap" --save "$id" > "$work/out"
    [ "$(names)" = "config.txt " ] || fail "the saved diff got into the next one (TMPDIR=$dir): $(cat "$work/out")"
    rm -r "$(dirname "$(saved)")"
  done
  [ -z "$(ls -A tmp)" ] && [ "$status" = "$(git status --porcelain)" ] || fail "left files in the project (TMPDIR=$dir)"
done
[ "$index" = "$(cksum < .git/index)" ] || fail "snapshot changed the index"

# Bytes that are no valid text, long letters and files that git treats as binary.
id="$("$snap")"
printf '\351raw-text\n' > latin.py
printf '\303\251\342\202\254\n' > utf8.py
echo 'logo.txt -diff' > .gitattributes
echo "a real edit" >> logo.txt
for locale in en_US.UTF-8 C.UTF-8 C; do
  LC_ALL=$locale save "$id" > "$work/out" 2> "$work/err" || fail "could not save with $locale"
  if grep -q raw-text "$work/out" "$work/err"; then fail "printed the content of a file"; fi
  [ "$(awk '/^lines /{ sum += $3 } END { print sum }' "$work/out")" = "$(wc -c < "$(saved)" | tr -d ' ')" ] || fail "wrong byte counts with $locale"
done
grep -q 'CONTENT NOT SHOWN: a/logo.txt' "$work/out" || fail "did not say that a change is hidden"

# A hidden change and a hidden deletion can be read with the two IDs in the list, also if HEAD is older.
echo "uncommitted work" >> logo.txt
echo gone > gone.txt
echo 'gone.txt -diff' >> .gitattributes
id="$("$snap")"
echo "agent work" >> logo.txt
rm gone.txt
save "$id" -W > "$work/out"
[ "$(grep -c 'CONTENT NOT SHOWN' "$work/out")" = 2 ] || fail "did not mark both hidden changes"
before="$(sed -n 's/^BEFORE: //p' "$(saved).files")"
after="$(sed -n 's/^STATE: //p' "$(saved).files")"
[ "$before" = "$id" ] || fail "wrong ID for the state before"
[ "$(git diff --text --no-textconv "$before" "$after" -- logo.txt gone.txt | grep '^[-+][^-+]')" = "-gone
+agent work" ] || fail "the IDs don't show the hidden lines"

# Files that git was told to ignore changes in, and files that a sparse checkout left out.
git clone -q "$p" "$work/flags"
cd "$work/flags"
git update-index --assume-unchanged config.txt
git update-index --skip-worktree logo.txt
index="$(cksum < .git/index)"
id="$("$snap")"
save "$id" | grep -q '^EMPTY: ' || fail "marked files look changed"
echo agent >> config.txt
echo agent >> logo.txt
save "$id" > "$work/out"
[ "$(names)" = "config.txt logo.txt " ] || fail "a marked file hid its change: $(cat "$work/out")"
[ "$index" = "$(cksum < .git/index)" ] || fail "snapshot changed the marks in the real index"
git clone -q "$p" "$work/sparse"
cd "$work/sparse"
git sparse-checkout set --no-cone /api > /dev/null 2>&1
[ ! -e config.txt ] || fail "the test needs a sparse checkout"
id="$("$snap")"
save "$id" | grep -q '^EMPTY: ' || fail "a sparse checkout looks changed"
echo agent >> api/code.txt
save "$id" > "$work/out"
[ "$(names)" = "api/code.txt " ] || fail "wrong changes in a sparse checkout: $(cat "$work/out")"
cd "$p"
index="$(cksum < .git/index)"

# A text conversion that drops lines must not hide a change.
git config diff.summary.textconv 'head -n 1'
printf 'config.txt diff=summary\n' > .gitattributes
printf 'header\nold\n' > config.txt
id="$("$snap")"
save "$id" -W | grep -q '^EMPTY: ' || fail "an unchanged project is not empty"
printf 'header\nnew\n' > config.txt
save "$id" -W > "$work/out"
[ "$(names)" = "config.txt " ] || fail "a text conversion hid a change: $(cat "$work/out")"
echo code >> api/code.txt
save "$id" -W > "$work/out"
[ "$(names)" = "api/code.txt config.txt " ] || fail "a text conversion hid one of two changes: $(cat "$work/out")"
for text in "$(cat "$(saved)")" "$("$snap" "$id")"; do
  [ "$(grep -xc -e '-old' -e '+new' <<< "$text")" = 2 ] || fail "a text conversion hid the changed lines"
done
[ "$index" = "$(cksum < .git/index)" ] || fail "snapshot changed the index"
cd "$work"
ok "snapshot covers the whole project from any folder, stays out of it, and counts bytes"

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

# Choosing models.
entry() { printf ',{"modelId":"%s","name":"x","description":"x","_meta":{"copilotUsage":"1x","copilotEnablement":"%s"}}' "$1" "${2:-enabled}"; }
model() { sed -n 's/^model: //p' "$p/.github/agents/$1.agent.md"; }
tag() { grep '· .*\]$' "$p/.github/agents/$1.agent.md"; }
chosen() { grep '^model ' "$p/.github/.copilot-orchestrator" || true; }
same_agents() { diff -r -x .copilot-orchestrator "$repo/template/.github" "$p/.github" > /dev/null; }
{
  entry claude-opus-5.5; entry claude-sonnet-5.5; entry blocked-model disabled; entry new-model unconfigured
  entry 'bad|name&'; entry 'bad name'; entry 'local/qwen_3:7b'
  # Spaces, another order of the keys, and text that looks like a model.
  printf ', { "_meta" : { "copilotEnablement" : "disabled" }, "modelId" : "blocked-too" }'
  printf ', { "description" : "a } {\\"modelId\\":\\"fake\\"}", "modelId" : "gpt-9", "_meta" : null }'
} > "$work/models"
p="$work/models project"
mkdir "$p"
printf '0\nx\n5\n4\n\n3\n' | install --models "$p" > "$work/out"
[ "$(grep '^  [0-9]\. ' "$work/out" | head -n 4)" = "  1. claude-opus-5.5
  2. claude-sonnet-5.5
  3. local/qwen_3:7b
  4. gpt-9" ] || fail "wrong model list: $(cat "$work/out")"
grep -q "  5\. " "$work/out" && fail "listed a model that can't be used"
[ "$(grep -o 'Type a number from 1 to 4' "$work/out" | wc -l | tr -d ' ')" = 3 ] || fail "accepted an invalid answer"
for f in orchestrator-antigravity orchestrator-careful; do [ "$(model $f)" = '["gpt-9"]' ] || fail "$f has the wrong model"; done
[ "$(tag orchestrator-careful)" = "🔴 [CAREFUL · gpt-9]" ] || fail "wrong tag: $(tag orchestrator-careful)"
cmp "$repo/template/.github/agents/reviewer.agent.md" "$p/.github/agents/reviewer.agent.md"
[ "$(model reviewer-opus)" = '["local/qwen_3:7b"]' ] || fail "wrong second reviewer"
[ "$(diff "$repo/template/.github/agents/reviewer-opus.agent.md" "$p/.github/agents/reviewer-opus.agent.md" | grep -c '^>')" = 2 ] || fail "changed more than the model and the tag"
[ "$(chosen)" = "model worker gpt-9
model reviewer-opus local/qwen_3:7b" ] || fail "wrong saved choice: $(chosen)"
grep -q '/model gpt-9$' "$work/out" || fail "next steps name the wrong model"
ruby -rjson -e 'a, b = File.readlines(ARGV[0]).map { |l| JSON.parse(l) }; exit a["method"] == "initialize" && b["method"] == "session/new" && b["params"]["cwd"].start_with?("/")' "$work/copilot-asked" || fail "wrong request to Copilot"
ok "--models lists the usable models and changes only the model and the tag"

: > "$work/copilot-runs"
choice="$(chosen)"
cp -R "$p" "$work/models-kept"
install "$p" < /dev/null > /dev/null # only changes the order of the lines in the marker
diff -r -x .copilot-orchestrator "$work/models-kept" "$p" || fail "an update changed the models"
[ "$(chosen)" = "$choice" ] || fail "an update forgot the choice"
rm -rf "${work:?}/models-kept"
cp -R "$p" "$work/models-kept"
echo old > "$p/.github/agents/reviewer-opus.agent.md"
install --force "$p" < /dev/null > /dev/null
diff -r "$work/models-kept" "$p" || fail "--force forgot the choice"
[ ! -s "$work/copilot-runs" ] || fail "an update asked Copilot"
ok "updates keep the choice"

refute install --models "$p" < /dev/null                # no answers
if printf '1\n1\n' | install --models "$p" > /dev/null 2>&1; then fail "the third answer was missing"; fi
if printf '1\n1\n1\nn\n' | install --models "$p" > /dev/null 2>&1; then fail "replaced files without consent"; fi
diff -r "$work/models-kept" "$p" || fail "a stopped --models changed files"
printf '\n\n\n' | install --models "$p" > "$work/out"
diff -r "$work/models-kept" "$p" || fail "Enter did not keep the choice"
grep -q 'Enter = gpt-9, your choice' "$work/out" || fail "did not show the current choice"
printf 'r\nr\nR\n' | install --models --force "$p" > /dev/null
same_agents && [ -z "$(chosen)" ] || fail "r should restore the template"
printf '3\n3\n3\n' | install --models --force "$p" > /dev/null
uninstall --all "$p" > /dev/null
[ -z "$(ls -A "$p")" ] || fail "uninstall left files after a model choice"
ok "--models can keep, change, reset and cancel, and uninstall still works"

# The same model from Copilot and from your own API key. A number means exactly that one.
for id in claude-sonnet-5.5 anthropic/claude-sonnet-5.5 claude-opus-5.5 anthropic/claude-opus-5.5; do entry "$id"; done > "$work/models"
check_billing() { # <prefix> <what ran>
  for f in orchestrator-antigravity orchestrator-careful reviewer; do [ "$(model $f)" = "[\"$1claude-sonnet-5.5\"]" ] || fail "$2: $f can use another provider"; done
  [ "$(model reviewer-opus)" = "[\"$1claude-opus-5.5\"]" ] || fail "$2: reviewer-opus can use another provider"
  grep -q "/model $1claude-sonnet-5.5\$" "$work/out" || fail "$2: next steps name another provider"
}
for pick in "2 2 4 anthropic/" "1 1 3"; do
  read -r a b c prefix <<< "$pick"
  printf '%s\n' "$a" "$b" "$c" | install --models --force "$p" > "$work/out"
  check_billing "${prefix:-}" "choice"
  install "$p" < /dev/null > "$work/out"
  check_billing "${prefix:-}" "update"
  install --force "$p" < /dev/null > "$work/out"
  check_billing "${prefix:-}" "forced update"
  printf '\n\n\n' | install --models "$p" > "$work/out"
  check_billing "${prefix:-}" "Enter"
done
cp -R "$p" "$work/pinned"
uninstall --all "$work/pinned" > /dev/null
[ -z "$(ls -A "$work/pinned")" ] || fail "uninstall left files after a provider choice"
printf 'r\nr\nr\n' | install --models --force "$p" > "$work/out"
same_agents || fail "r did not restore the template"
grep -q '/model claude-sonnet-5.5$' "$work/out" || fail "next steps name the wrong automatic model"
ok "a chosen model keeps its provider until you change it"

entry anthropic/claude-sonnet-5.5 > "$work/models"
printf '\n\n\n' | install --models "$p" > "$work/out"
same_agents || fail "the recommended models changed the template"
grep -q 'Enter = anthropic/claude-sonnet-5.5, recommended\]' "$work/out" || fail "did not recommend the own-key model"
grep -q 'Enter = claude-opus-5.5, not available to you, recommended\]' "$work/out" || fail "did not warn about the missing model"
grep -q '/model anthropic/claude-sonnet-5.5$' "$work/out" || fail "next steps name the wrong own-key model"
install "$p" < /dev/null > "$work/out"
grep -q '/model claude-sonnet-5.5 .*own API key: anthropic/claude-sonnet-5.5)' "$work/out" || fail "an update guessed who bills you"
ok "own-key models and missing models are shown as such"

# Waits 1 second for a Copilot that hangs, instead of 20.
mkdir "$work/fast" "$work/no-perl"
cat > "$work/fast/perl" <<FAKE
#!$BASH
args=()
for arg; do args+=("\${arg/alarm 20/alarm 1}"); done
exec "$(command -v perl)" "\${args[@]}"
FAKE
printf '#!/bin/sh\nexit 2\n' > "$work/no-perl/perl"
chmod +x "$work/fast/perl" "$work/no-perl/perl"
cp -R "$p" "$work/before-models"
for state in signed-out hang "" not-installed no-perl; do # an empty list means that only Auto is offered
  printf '%s' "$state" > "$work/models"
  path="$work/fast:$PATH"
  case "$state" in not-installed) path=/usr/bin:/bin ;; no-perl) path="$work/no-perl:$PATH" ;; esac
  if PATH="$path" install --models "$p" < /dev/null > "$work/out" 2>&1; then fail "--models worked without models ($state)"; fi
  case "$state" in "") want="only offers Auto" ;; not-installed) want="not installed" ;; no-perl) want="needs Perl" ;; *) want="copilot login" ;; esac
  grep -q "$want.*Nothing was changed" "$work/out" || fail "wrong reason ($state): $(cat "$work/out")"
  diff -r "$work/before-models" "$p" || fail "changed files without models ($state)"
done
ok "--models stops and says why if Copilot gives no models"

# In a terminal, the first install asks and an update doesn't. Ruby plays the terminal.
terminal() { # <answers> <command...>
  ruby -rpty -rtimeout -e '
    PTY.spawn(*ARGV[1..]) do |out, input, pid|
      input.write(ARGV[0])
      text = +""
      begin
        Timeout.timeout(60) { loop { text << out.readpartial(4096) } }
      rescue EOFError, Errno::EIO
      end
      puts text
      exit Process.wait2(pid)[1].exitstatus
    end' "$@"
}
entry gpt-9 > "$work/models"
rm -rf "${p:?}"
mkdir "$p"
terminal $'1\n\n\n' "$BASH" "$repo/install.sh" "$p" > "$work/out" || fail "install in a terminal failed: $(cat "$work/out")"
[ "$(chosen)" = "model worker gpt-9" ] || fail "the first install didn't ask"
: > "$work/copilot-runs"
terminal "" "$BASH" "$repo/install.sh" "$p" > /dev/null
[ ! -s "$work/copilot-runs" ] || fail "an update in a terminal asked"
rm -rf "${p:?}"
mkdir "$p"
terminal "" "$BASH" "$repo/install.sh" --force "$p" > /dev/null
[ ! -s "$work/copilot-runs" ] || fail "--force asked for models"
same_agents || fail "--force changed the models"
rm -rf "${p:?}"
mkdir "$p"
# shellcheck disable=SC2016 # for the inner bash
PATH="$work/bin:$PATH" terminal $'1\n\n\n' "$BASH" -c 'cd / && "$BASH" -s -- "$1" < "$2"' _ "$p" "$repo/install.sh" > "$work/out" || fail "piped install in a terminal failed: $(cat "$work/out")"
[ "$(chosen)" = "model worker gpt-9" ] || fail "the first piped install didn't ask"
rm -rf "${p:?}"
mkdir "$p"
echo signed-out > "$work/models"
terminal "" "$BASH" "$repo/install.sh" "$p" > "$work/out" || fail "install without a model list failed"
grep -q "Installing the recommended models" "$work/out" || fail "did not say that it falls back"
same_agents || fail "did not fall back to the recommended models"
ok "the first install in a terminal asks, also under curl | bash, and updates don't"

echo "All tests passed (bash $BASH_VERSION)"
