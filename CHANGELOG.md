# Changelog

## v1.7.1 - 2026-12-16

- `copilot-instructions.md` is useful before you fill it in: it has general rules, more examples, and a sentence that lets Copilot fill it in for you. Agents are told to skip what still says TODO. An update never replaces your file, so only new installs get it
- The README starts with what the project is for, who should and shouldn't use it, and a quick start

## v1.7.0 - 2026-12-16

Fixes from a third outside review, tried in five live runs. `benchmarks/` has the details. The highest number of reviews stays the same: two calls in everyday mode, and five in careful mode.

Review diff

- Git's text conversion (`textconv`) can no longer hide a change. Before, the diff could be empty or leave out a file without a warning
- Changes in files marked `assume-unchanged` or `skip-worktree` show up too
- The list of files has the IDs before and after, so a reviewer can read a change or a deletion that git only shows as "Binary files differ"

Agents

- The agent must settle every finding in a reply before it looks at the verdict, also after the last review. Before, a hang that a reviewer called a side note stayed in the code next to a PASS
- A follow-up review can be about fixes, about parts of the first diff that nobody read, or both. It gets the request and the exact lines, and doesn't start the first review again
- If nothing was edited after the review, the checks don't run again
- The summary has one line about what really happened: which reviews ran, what is open, and whether the last edit was reviewed
- Repeating the project's checks no longer counts as a reviewer's own test
- A reviewer that only reads missed lines doesn't need its own test script, which made such a review much cheaper in one try

Tests

- `tests/check-review.rb` rejects replies with blank or contradictory findings and an unknown coverage, and no longer confuses unread command output with unread code

## v1.6.0 - 2026-12-16

Fixes from a second outside review, tried in five live runs. **The agents cost more than before**, because risky fixes now get a second review: `orchestrator-antigravity` was about 29% cheaper than Opus alone in this small test, and `orchestrator-careful` was more expensive than Opus alone on concurrent code. `benchmarks/` has the details.

Review diff

- It covers the whole project when Copilot runs in a subfolder and git's `diff.relative` is on. Before, changes outside that folder were missing
- It is never saved inside the project, also if `TMPDIR` points there
- Files in other encodings no longer stop the save on macOS
- The list of files, with their lines and bytes, is saved next to the diff, so reviewers always have it. It marks files whose change git doesn't show

Agents

- A reviewer can only say PASS if it read all functional changes and their tests. Otherwise the review is INCOMPLETE. That its own test script was blocked is reported separately
- A crash, hang or wrong result is always a must-fix, however rare, also if a reviewer calls it a note
- Checking and reviewing are separate steps. After the fixes, the agent must write down whether a follow-up review is needed, not needed or blocked, and it compares with the state that was really reviewed
- Reviewers mark risky fixes, such as those in concurrent code, and those always need a follow-up
- A check passes only with the output the project asks for, such as nothing from `gofmt -l`

Tests

- The template check tests the limits as whole numbers, so "at most 30" no longer passes for "at most 3"
- `tests/check-review.rb` finds contradictions in a reviewer's reply, such as a PASS for code it didn't read

## v1.5.0 - 2026-12-16

Fixes from an outside review. The new instructions were only tried in six small runs, so the costs in the README are still from v1.3.0's tests.

Installer

- A model chosen by number keeps its provider. Before, choosing `anthropic/claude-sonnet-5.5` was saved as "recommended", and Copilot could use `claude-sonnet-5.5` and bill you through GitHub instead. If you chose a recommended model by number in v1.4.0, choose it again with `--models`
- An update no longer names a model to start with as if it were your choice when it can't know who bills you
- The model list is read with Perl's JSON parser, so spaces or another order in Copilot's reply don't matter

Agents

- The diff for the review goes into a new private file in the temp folder each time. Before, a failed save emptied `.github/agent-review.diff`, an old one could be reviewed by mistake, and a link there could overwrite another file
- The snapshot is its own command before the first edit. If there is none, the agents must say so, not take a late one
- Requests such as "review this and tell me what to change" are read-only again
- Check results keep their exit status, so `test | tail` can't hide a failure. At most 3 repair rounds per request
- Fixes that differ from what the reviewer said, or touch something risky, should get a short second look. In everyday mode that is at most one
- Reviewers say whether their own test script ran and what they didn't read. They never probe live services or real data, and check large generated files with targeted commands
- The template check tests each step of the instructions, and who can call each agent

Documentation

- Corrected the time of `orchestrator-antigravity`: 455 seconds, not "about 390". The wrong number left out a slow run
- `benchmarks/` has the data behind the README's numbers and their limits

## v1.4.0 - 2026-12-16

- The first install in a project lists the models your Copilot account can use, including those from your own API key, and lets you pick the worker, the reviewer and careful mode's second reviewer. Enter keeps the recommended model
- `install.sh --models` changes the choice later. Updates keep it
- If Copilot is missing, signed out or only offers Auto, the installer says so and uses the recommended models
- The next steps after an install name the model to start with, also for your own API key
- The agents' texts no longer name a model, except in the colored tag, which shows the one you chose
- Uninstalling a project with your own model choice needs this version's `uninstall.sh`. Older ones stop without changing anything

## v1.3.0 - 2026-12-16

**Update from any earlier version.** Copilot CLI 1.0.126 ignores the field names those versions used for models, so the implementer ran on the session's model, which the README told you to set to Opus.

The agents were run on real tasks for the first time, in more than 150 runs, and the old design cost about as much as Opus alone, or more. This version replaces it. The README has the measurements.

Agents

- Sonnet now does the whole job in one go, and reviewers with fresh eyes check the result. Before, Opus planned and handed the work to a Sonnet `implementer`, which is gone
- `orchestrator-antigravity` gets one review by the new `reviewer` agent, on Sonnet. It doesn't need Opus
- `orchestrator-careful` gets two reviews at the same time, by `reviewer` and by `reviewer-opus` on Opus. In testing, each missed a mistake that the other found
- A reviewer reads the real diff from `.github/agent-review.diff`, with whole functions around each change. Before, a worker pasted it into its report, where lines could get lost
- A reviewer must write down how every function that the new code calls can fail, and run a script that tries it. Without that list, reviews kept missing the same kind of crash
- Checks get a time limit, so a deadlock shows up as an error instead of a long wait
- Model settings use the names Copilot reads: `model` as a list, `model-policy` and `reasoning-effort`. The template check rejects fields that Copilot ignores
- The agents must not weaken, skip or delete a test to make it pass, or run `git stash`, `reset` and similar commands on your work
- The agents also accept Claude models from your own API key. The README explains the setup
- Start with `--model claude-sonnet-5.5`, not Opus. The agents switch to Sonnet if you pick another model

Scripts

- An update deletes the old `implementer.agent.md` after asking, if this project installed it
- `uninstall.sh` removes installs from older versions too, and keeps a `reviewer.agent.md` or `implementer.agent.md` that you wrote yourself

## v1.2.5 - 2026-12-15

- Changes made by the final build, lint or tests are now reviewed. File statistics can look the same after such a change, so the implementer compares snapshots
- `orchestrator-antigravity` reads the whole diff when it is under about 150 lines. Before, it could skip small files
- Diffs stop at about 150 lines, even inside one large hunk. Large generated or data files get a sample and a check
- The template check covers the exact models, reasoning effort and required instructions, so a costly mistake can't slip in
- README: the credit limit is per session, not per response, and the quick-start commands now set the model

## v1.2.4 - 2026-12-15

- Uninstall and update work if the marker file gets Windows line endings. Before, uninstall said you had edited the files, and an update left lines behind in `.gitignore`
- The hand-off log always goes to the project's `.github` folder, even if Copilot runs the hook from a subfolder
- The implementer's 30-line report limit no longer covers "Not in snapshot" lines
- `orchestrator-careful` no longer mentions a plan file, which it doesn't use
- The tests run under `nohup` and other programs that ignore signals

## v1.2.3 - 2026-12-15

Scripts

- If an install, update or uninstall fails or is interrupted at any step, your files are put back as they were, including permissions and empty folders
- A `.gitignore` that is not plain text, such as UTF-16, is left alone and the script stops. Before, uninstall could destroy it
- Edits you make while the installer is running are kept, and the install stops. v1.2.2 could overwrite them
- A `.github/.copilot-orchestrator` file with content this project didn't write is left alone. Before, it was overwritten
- `uninstall.sh` no longer reports success when it couldn't reach the files

Agents

- A missing snapshot is no longer treated as broken code. The review uses old and new lines from the report instead
- A plan that ran out of repairs is marked `failed`, not `done`
- Only a finished plan with a Plan ID can be replaced without asking, and the ID is checked again before each edit
- `orchestrator-careful` no longer asks for diffs of git-ignored files, which can't exist

## v1.2.2 - 2026-12-15

Scripts

- A failed install changes nothing. Before, it could leave a cut-off `copilot-instructions.md` that the next install accepted, report edits you didn't make, or let uninstall delete a file that was already there
- `uninstall.sh` checks permissions first. Before, a read-only folder could stop it half way
- The template check rejects duplicate tools that hide a missing one, and unknown hook versions

Agents

- Each request keeps its first snapshot for the final review, so a failed first attempt can't drop out of it
- Changes to git-ignored files are reported and reviewed separately, because snapshots can't show them
- Each plan has an ID that the implementer checks, and antigravity asks before replacing a plan it didn't write
- Every status has a clear next step, and a failed check never counts as a warning

## v1.2.1 - 2026-12-15

- `uninstall.sh` removes nothing if you changed an agent or hook file, unless you use `--force`. In v1.2.0 it deleted the other files, which could leave a hook calling a missing script
- A failed install can be uninstalled or run again. In v1.2.0 uninstall refused to clean it up
- `install.sh` stops before changing anything if `orchestrator.agent.md` is a folder
- The hand-off log reads agent names from JSON that is split across lines
- Read-only requests no longer take a snapshot
- Both orchestrators now say what to do with `DONE_WITH_WARNINGS`, and antigravity with `FAILED`
- The template check rejects empty, nested and non-text model lists, and wrong hook settings
- README: snapshots can't tell who made a change, and the fallback model name is in GitHub's CLI reference

## v1.2.0 - 2026-12-15

Agents

- Reviews show only what changed since the agents started, even in files you were already editing. The new `.github/hooks/snapshot.sh` records the project before they start
- `orchestrator-antigravity` reviews every high-risk file: login, payments, migrations, dependencies, configuration, deletions, public APIs and private data
- Both modes answer questions, reviews and plan requests without changing files
- The implementer no longer appears in the `/agent` list

Scripts

- `uninstall.sh` keeps agent and hook files you changed. Use `--force` to delete them
- `install.sh` checks permissions and symbolic links before it changes anything. It now refuses to install through a symbolic link
- The README states a minimum Copilot CLI version: 1.0.115
- The template check covers tools, models and hooks, and tests itself

## v1.1.0 - 2026-12-15

Agents

- The implementer has a new CHECK MODE that shows diffs word for word and runs checks without editing. Before, its short report format could turn a diff into a summary
- Reviews now cover new files, which plain `git diff` leaves out
- The agents note your uncommitted changes, leave them alone and keep them out of the review
- `orchestrator-antigravity` skips the plan file for tiny edits, which saves a subagent call
- The implementer's tag no longer says "Sonnet", since a fallback model may be running

Scripts

- `install.sh --ref <tag>` installs a specific version with `curl | bash`
- `agent-runs.log` records only the time, event and agent name. Before, it also stored each subagent's full response
- `uninstall.sh` keeps trailing blank lines in `.gitignore` and handles Windows line endings
- The installer accepts `Yes` in any case and works through a symlink; both scripts accept `--`
- CI checks the hook JSON and the agent frontmatter

## v1.0.1 - 2026-12-15

- Fixed the piped install failing with "template file missing" on Linux when run with `| /bin/bash`

## v1.0.0 - 2026-12-15

First release.

- Agents: `orchestrator-antigravity`, `orchestrator-careful` and the shared `implementer`
- `implementer` falls back to `gemini-4-hydrogen`; `gemini-3.8-flash`, used before this release, is no longer on GitHub's supported-models list
- Hooks that log each subagent hand-off to `.github/agent-runs.log`
- `install.sh`: install and update, from a clone or with `curl | bash`
- `uninstall.sh`
- CI: shellcheck, and install/uninstall tests on macOS and Ubuntu
