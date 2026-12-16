#!/usr/bin/env bash
# Installs or updates the Copilot CLI agents in a project.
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
Usage: install.sh [--models] [--force] [--ref <tag-or-branch>] [project-path]

Installs or updates the agents in project-path (default: current directory).
The first install in a project asks which models to use. Updates keep your choice.
An existing $INSTRUCTIONS is never overwritten.

  --models      choose the models again
  --force       replace changed agent and hook files without asking, and
                don't ask for models unless you also give --models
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

# Reads the user's answer. Fails if there is none.
ask() {
  printf '%s' "$1"
  answer=""
  if [ "$remote" -eq 1 ]; then
    # stdin is the script itself under curl | bash, so ask the terminal.
    { read -r answer < /dev/tty; } 2>/dev/null || [ -n "$answer" ]
  else
    read -r answer || [ -n "$answer" ]
  fi
}

# Puts the models this account can use in $models, or the reason why not in $problem.
# It opens a session the way an editor does and sends no prompt, so it uses no credits.
# Ids with unusual characters are dropped, because they go into files and commands.
fetch_models() {
  models="" problem="Copilot CLI is not installed"
  command -v copilot > /dev/null || return 1
  problem="Reading the model list needs Perl with its JSON::PP module"
  perl -MJSON::PP -MIPC::Open2 -e 1 2> /dev/null || return 1
  echo "Asking Copilot which models you can use..."
  mkdir "$tmp/empty"
  # shellcheck disable=SC2016 # Perl's variables, not the shell's
  models="$(cd "$tmp/empty" && perl -MJSON::PP -MIPC::Open2 -MCwd -e '
    my $json = JSON::PP->new;
    my $status = 1;
    my $pid = open2(my $out, my $in, "copilot", "--acp", "--disable-builtin-mcps");
    $SIG{PIPE} = "IGNORE";
    $SIG{ALRM} = sub { kill "TERM", $pid; exit $status };
    alarm 20;
    print $in $json->encode($_), "\n" for
      { jsonrpc => "2.0", id => 1, method => "initialize", params => { protocolVersion => 1, clientCapabilities => {} } },
      { jsonrpc => "2.0", id => 2, method => "session/new", params => { cwd => getcwd(), mcpServers => [] } };
    $in->flush;
    while (defined(my $line = <$out>)) {
      my $reply = eval { decode_json($line) };
      next unless ref $reply eq "HASH" && !exists $reply->{method} && ($reply->{id} // "") eq "2";
      my $list = eval { $reply->{result}{models}{availableModels} };
      for my $model (ref $list eq "ARRAY" ? @$list : ()) {
        next unless ref $model eq "HASH" && ($model->{modelId} // "") =~ /\A[A-Za-z0-9._:\/\@+-]+\z/;
        my $meta = ref $model->{_meta} eq "HASH" ? $model->{_meta} : {};
        print "$model->{modelId}\n" if ($meta->{copilotEnablement} // "enabled") eq "enabled";
        $status = 0;
      }
      last;
    }
    close $in; # Copilot stops by itself now, within 2 seconds or it is stopped
    alarm 2;
    waitpid $pid, 0;
    exit $status;
  ' 2> /dev/null)" || models=""
  case "$models" in
    "") problem="Copilot gave no model list. Sign in with 'copilot login', or update it with 'copilot update'"
      return 1 ;;
    auto) problem="Your Copilot plan only offers Auto, and the agents can't run on Auto. See Requirements in the README" ;;
  esac
  models="$(printf '%s\n' "$models" | grep -vx auto)"
}

usable() { printf '%s\n' "$models" | grep -qxF -e "$1"; }

# Asks for the model of one role. $2 is the saved choice, $3 the recommended models. Changes $choice.
choose_model() {
  local id n shown="$2, your choice"
  if [ -z "$2" ]; then
    shown="${3%% *}"
    for id in $3; do if usable "$id"; then shown="$id"; break; fi; done
    usable "$shown" || shown="$shown, not available to you"
    shown="$shown, recommended"
  elif ! usable "$2"; then
    shown="$shown, not available to you"
  fi
  while :; do
    ask "$1 [Enter = $shown]: " || { echo; die "no answer. Nothing was changed."; }
    case "$answer" in
      "") return ;;
      r|R) choice=""; return ;;
    esac
    n=0
    for id in $models; do
      n=$((n + 1))
      if [ "$n" = "$answer" ]; then choice="$id"; return; fi
    done
    echo "Type a number from 1 to $n, press Enter, or type r for the automatic choice."
  done
}

# Writes the chosen models into the copy of the template. $1 is 1 to ask for them first.
set_models() {
  local role label files f id n=0 best saved="" choice
  if [ -e "$target/$MARKER" ]; then saved="$(marker | sed -n 's/^model //p')"; fi
  if [ "$1" -eq 1 ]; then
    printf '\nModels you can use:\n'
    for id in $models; do n=$((n + 1)); echo "  $n. $id"; done
    printf '\nType a number to use exactly that model, also after updates. Press Enter to keep the one shown.\n'
    printf 'Type r to let updates and your account decide. Names with a / use your own API key or provider.\n'
    printf 'Only the recommended models were tested well. A small model as the worker can skip the review.\n\n'
  fi
  for role in worker reviewer reviewer-opus; do
    files=".github/agents/$role.agent.md"
    case "$role" in
      worker) label="Worker, does the job"
        files=".github/agents/orchestrator-antigravity.agent.md .github/agents/orchestrator-careful.agent.md" ;;
      reviewer) label="Reviewer, checks every change" ;;
      *) label="Second reviewer, careful mode only" ;;
    esac
    best="$(sed -n 's/^model: *//p' "$src/${files%% *}" | tr -d '[]"' | tr -s ', ' ' ')"
    choice="$(printf '%s\n' "$saved" | sed -n "s/^$role //p" | tail -n 1)"
    if [ "$1" -eq 1 ]; then choose_model "$label" "$choice" "$best"; fi
    if [ "$role" = worker ]; then
      worker="$choice"
      for id in $best; do [ -n "$worker" ] || ! usable "$id" || worker="$id"; done
      # Without a choice or a list, we don't know who bills the user, so name both.
      [ -n "$worker" ] || worker="${best%% *}   (with your own API key: ${best##* })"
    fi
    # No choice leaves the template as it is, so updates can change the recommended model.
    [ -n "$choice" ] || continue
    choices="${choices}model $role $choice
"
    for f in $files; do
      sed -e "s|^model: .*|model: [\"$choice\"]|" -e "s|^\(.* \[[A-Z]* · \).*\]\$|\1$choice]|" "$root/template/$f" > "$src/$f"
    done
  done
}

# Everything runs from main so a partly downloaded script does nothing.
main() {
  local force=0 pick=0 ref="" remote=0 script="${BASH_SOURCE[0]:-}" link root src f files line answer old changes=""
  local models="" problem="" choices="" worker=""

  while [ $# -gt 0 ]; do
    case "$1" in
      --force) force=1 ;;
      --models) pick=1 ;;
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

  tmp="$(mktemp -d)"
  # When piped, some bash versions report bash's own path here, so look for the template too.
  if [ -f "$script" ] && [ -d "$(dirname "$script")/template/.github" ]; then
    [ -z "$ref" ] || die "--ref only works when piped from curl. In a clone, run: git checkout $ref"
    root="$(cd "$(dirname "$script")" && pwd -P)"
    [ "$target" != "$root" ] || die "that is the installer's own folder. Pass your project's path: ./install.sh /path/to/project"
  else
    remote=1
    root="$tmp/repo"
    mkdir "$root"
    ref="${ref:-main}"
    echo "Downloading $REPO ($ref)..."
    curl -fsSL "https://github.com/$REPO/archive/$ref.tar.gz" -o "$tmp/repo.tgz" || die "could not download $ref"
    tar -xzf "$tmp/repo.tgz" -C "$root" --strip-components=1
  fi

  for f in $FILES $INSTRUCTIONS; do
    [ -f "$root/template/$f" ] || die "template file missing: $f. To install an older version, use the install.sh from that version too."
  done

  # Choose the models in a copy of the template. Everything below installs that copy.
  src="$tmp/template"
  cp -R "$root/template" "$src"
  if [ "$pick" -eq 1 ]; then
    fetch_models || die "$problem. Nothing was changed."
  elif [ ! -e "$target/$MARKER" ] && [ "$force" -eq 0 ] && [ -t 1 ] &&
    { if [ "$remote" -eq 1 ]; then { : < /dev/tty; } 2> /dev/null; else [ -t 0 ]; fi; }; then
    if fetch_models; then
      pick=1
    else
      printf '%s.\nInstalling the recommended models. To choose others later, run this again with --models.\n\n' "$problem"
    fi
  fi
  set_models "$pick"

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
    printf 'These existing files in %s will change:\n%s' "$target" "$changes"
    ask "Continue? [y/N] " || true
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

  # The marker holds the .gitignore lines we added and a fingerprint of each file, for uninstall,
  # and the models you chose, for updates.
  if [ -e "$target/$MARKER" ]; then marker | grep -xF "$IGNORES" > "$stage/$MARKER" || true; fi
  printf '%s' "$choices" >> "$stage/$MARKER"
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
  1. Replace each TODO in $INSTRUCTIONS, or ask Copilot to. The file says how.
  2. Start (or restart) Copilot from the project folder:  copilot
  3. Pick the working model, never Auto:                  /model $worker
  4. Pick a mode:                                         /agent
       orchestrator-antigravity   everyday work, lowest cost
       orchestrator-careful       risky work: two reviewers instead of one

To change the models later, run the installer again with --models.
NEXT
}

main "$@"
