# copilot-orchestrator

Two-model orchestration for GitHub Copilot CLI. Claude Opus 5.5 plans and reviews. Claude Sonnet 5.5, at half the price per token, reads the code, makes the edits and runs the tests.

| Agent | Tag | What it does | Estimated savings vs Opus 5.5 alone |
|---|---|---|---|
| `orchestrator-antigravity` | 🟣 | Opus writes one plan, Sonnet executes all of it, Opus reviews at the end (small changes in full, otherwise the new, high-risk and riskiest files), and steps in when something breaks. Tiny edits skip the plan | ~30-40% |
| `orchestrator-careful` | 🔴 | Opus splits the work into small tasks and reviews every one | ~20-30% |
| `implementer` | 🟢 | The shared Sonnet worker. The orchestrators call it; you don't pick it yourself | |

**The savings are estimates, not measurements.** They assume the implementer handles about 75-80% of the tokens, plus some hand-off overhead. [Check your own numbers](#check-your-savings).

## Requirements

- macOS or Linux
- [GitHub Copilot CLI](https://docs.github.com/en/copilot/how-tos/copilot-cli/set-up-copilot-cli/install-copilot-cli) 1.0.115 or newer. Check with `copilot --version`, update with `copilot update`. This minimum comes from the [CLI changelog](https://github.com/github/copilot-cli/blob/main/changelog.md) (Opus 5.5 arrived in 1.0.89, the fallback model in 1.0.115), not from testing each version
- A Copilot plan that includes Claude Opus 5.5 and Claude Sonnet 5.5

## Install

Clone, then install into your project:

```bash
git clone https://github.com/alotfey/copilot-orchestrator.git
cd copilot-orchestrator
./install.sh /path/to/project
```

Or in one line, without cloning:

```bash
curl -fsSL https://raw.githubusercontent.com/alotfey/copilot-orchestrator/main/install.sh | bash -s -- /path/to/project
```

To pin a version, use its tag in both places:

```bash
curl -fsSL https://raw.githubusercontent.com/alotfey/copilot-orchestrator/v1.2.5/install.sh | bash -s -- --ref v1.2.5 /path/to/project
```

Then fill in `.github/copilot-instructions.md` in your project with your real build, test and lint commands. This saves credits on every run, because the agents stop searching for them.

The installer:

- adds three agents, three hook files and `copilot-instructions.md` under `.github/`
- never overwrites an existing `copilot-instructions.md`
- asks before replacing agent or hook files that differ (`--force` skips the question)
- deletes `.github/agents/orchestrator.agent.md`, the old version of these agents, after asking
- adds `.github/agent-runs.log` and `.github/agent-plan.md` to your `.gitignore`
- adds a small marker file, `.github/.copilot-orchestrator`, that `uninstall.sh` needs
- checks folders and permissions first, and stops before changing anything if a target is read-only or a symbolic link

## Use

From your project folder:

```bash
copilot
```

Then inside Copilot:

```
/model claude-opus-5.5
/agent
```

Pick a mode from the `/agent` list. **Never leave `/model` on Auto**: subagents then ignore their own model and use the session's.

You can also start straight in a mode:

```bash
copilot --agent orchestrator-antigravity --model claude-opus-5.5
```

```bash
copilot --agent orchestrator-careful --model claude-opus-5.5
```

Both modes also answer questions, explain code and write plans without changing files. Just ask.

### Which mode?

| Pick | When |
|---|---|
| `orchestrator-antigravity` | Everyday, low-risk work: features, small fixes, tests, refactors with good test coverage |
| `orchestrator-careful` | Mistakes are costly: payments, authentication, data migrations, or code with few tests |

## Check your savings

- `/usage` shows tokens and credits per model. Most tokens should be on Sonnet.
- `/subagents` shows which model each agent will use.
- `.github/agent-runs.log` has one line per hand-off: time, start or stop, and the agent's name. It stays out of git.
- `/limits set max-ai-credits 200` is an optional cap for the whole session. One credit is $0.01, so this is about $2. The minimum is 30, and Copilot can go slightly over, because it finishes the response it is working on.

The colored tags only show which agent is talking. `/usage` is the proof.

## Update

```bash
cd copilot-orchestrator
git pull
./install.sh /path/to/project
```

This updates the agents and hooks and keeps your `copilot-instructions.md`. It lists the files that will change and asks first. If you installed with the one-liner, run it again.

## Uninstall

```bash
./uninstall.sh /path/to/project
```

Or without a clone:

```bash
curl -fsSL https://raw.githubusercontent.com/alotfey/copilot-orchestrator/main/uninstall.sh | bash -s -- /path/to/project
```

This removes the agents, the hooks and the `.gitignore` lines the installer added. It keeps `copilot-instructions.md`; add `--all` to delete that too, even if you wrote it yourself.

If you changed an agent or hook file after installing, uninstall lists it and removes nothing, because the files depend on each other. Copy what you want to keep, then add `--force`. Installs from before v1.2.0 always need `--force`, because older versions didn't record what you changed.

If the log or plan file exists, it stays, along with its `.gitignore` line.

## Troubleshooting

- **An install or uninstall failed:** fix the problem it names and run it again. If something fails or you press Ctrl-C, both scripts put your files back as they were. Only a hard stop, such as a power cut, can prevent that. Your originals are then in a `.github/.copilot-orchestrator-…/old` folder.
- **`.gitignore` is not plain text:** save it as UTF-8. Git can't read it in UTF-16 either.
- **The marker has content this project didn't write:** move your own text out of `.github/.copilot-orchestrator` and run it again.
- **Model not found:** type `/model`, copy the exact name, and put it on the `model` or `models` line of the files in `.github/agents/`.
- **The implementer won't start:** it uses `modelPolicy: "required"`, so Copilot refuses to run it if none of its models is available, instead of quietly coding on Opus. The models are `claude-sonnet-5.5`, then `gemini-4-hydrogen` as a fallback. Both names are in GitHub's [CLI reference](https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-command-reference), but your plan may not include them, so compare them with `/model`.
- **Changes to an agent file have no effect:** restart Copilot. It only loads agents at start.
- **`modelPolicy` or `reasoningEffort` is rejected:** run `copilot update` first. If that doesn't help, try the spelling `model-policy`.
- **Sonnet keeps making mistakes:** raise `reasoningEffort` in `implementer.agent.md` from `medium` to `high`. It costs more credits.

### Your uncommitted work

Before the agents change anything, `.github/hooks/snapshot.sh` records the state of your project, so Opus reviews only what changed after that, even in files you were already editing. Anything you edit while the agents are working shows up in the review too, because git can't tell who made a change. The script doesn't stage or change your files. Files that git ignores don't show up, so the agents are told to report those changes separately, with secret values hidden. Without a git repo there is no snapshot, and the agents are told to report old and new lines instead. The script stores a copy of new files that aren't ignored inside `.git` until git cleans up, so keep secrets in `.gitignore`.

The agents are told to leave your edits alone. That is an instruction, not a guarantee, so commit first if the work matters.

### Two sessions at once

Give each session its own [git worktree](https://git-scm.com/docs/git-worktree). Two sessions in one folder would edit the same files and share one plan file, `.github/agent-plan.md`. Antigravity mode is told to ask before replacing a plan it didn't write, and the implementer to stop if the plan changes. These are instructions, not a lock.

### Your edits to the agent files

An update replaces any edits you make to the agent files, after asking.

## Development

`tests/test.sh` tests both scripts in a temp folder. `ruby tests/check-template.rb` checks the agents and hooks, then breaks copies of them to prove the checks work. CI runs the tests on macOS and Ubuntu, along with shellcheck.

## References

| Choice in the files | Source |
|---|---|
| The planner explores read-only and writes a concrete plan with re-plan triggers; the executor edits, builds and tests; control returns to the planner on repeated failures or unexpected behavior | Antigravity docs [1]; InfoWorld [2] |
| Antigravity keeps one context; Copilot subagents start fresh, so `.github/agent-plan.md` carries the plan between them | The Batch [3]; Create custom agents [4] |
| Files in `.github/agents/` named `<name>.agent.md`, restart to reload, pick with `/agent` or `--agent` | Create custom agents [4] |
| `model`, `models`, `modelPolicy`, `reasoningEffort`, `infer`, `include-custom-instructions` | CLI command reference [5] |
| A session on Auto makes subagents ignore their model; a required policy refuses instead of substituting | CLI command reference [5] |
| Reports of subagents ignoring their declared model, which is why the files use `modelPolicy: "required"` | github/app issue [6]; microsoft/vscode issue [7] |
| `infer: false` on the orchestrators, so they are never called as subagents | CLI command reference [5] |
| Tool names `read`, `edit`, `search`, `execute`, `agent`, `todo` | Custom agents configuration [8] |
| Delegate small, well-defined tasks; the main agent reviews the results | Create custom agents [4] |
| Build and test commands in `.github/copilot-instructions.md`; explore, plan, code, verify; never commit secrets | Best practices [9] |
| `/usage`, `/subagents`, `/limits set max-ai-credits` | CLI command reference [5]; Set an AI credit limit [10] |
| `subagentStart` and `subagentStop` hooks | Hooks reference [11] |
| Model availability | Supported AI models [12] |
| Prices behind the estimates: Opus 5.5 $4/$20 and Sonnet 5.5 $2/$10 per 1M tokens in/out | Models and pricing [13] |
| Installing the CLI | Installing Copilot CLI [14] |

Not from a source: the scout brief (the cheap model reads so Opus reads less), the limit of 3 repairs, the short report format and the colored tags.

1. Antigravity docs, Choose a model: https://antigravity.google/docs/models
2. InfoWorld, Google adds multi-model Orchestrator to Antigravity: https://www.infoworld.com/article/4248403/google-adds-multi-model-orchestrator-gemini-4-hydrogen-to-antigravity.html
3. The Batch, Carbon, Hydrogen, Neon: https://www.deeplearning.ai/the-batch/carbon-hydrogen-neon-oh-my/
4. Create custom agents: https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/create-custom-agents-for-cli
5. CLI command reference: https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-command-reference
6. github/app issue 3775: https://github.com/github/app/issues/3775
7. microsoft/vscode issue 307572: https://github.com/microsoft/vscode/issues/307572
8. Custom agents configuration: https://docs.github.com/en/copilot/reference/custom-agents-configuration
9. Copilot CLI best practices: https://docs.github.com/en/copilot/how-tos/copilot-cli/cli-best-practices
10. Set an AI credit limit: https://docs.github.com/en/copilot/how-tos/copilot-cli/use-copilot-cli/set-session-limit
11. Hooks reference: https://docs.github.com/en/copilot/reference/hooks-reference
12. Supported AI models: https://docs.github.com/en/copilot/reference/ai-models/supported-models
13. Models and pricing: https://docs.github.com/en/copilot/reference/copilot-billing/models-and-pricing
14. Installing Copilot CLI: https://docs.github.com/en/copilot/how-tos/copilot-cli/set-up-copilot-cli/install-copilot-cli

## License

[MIT](LICENSE)
