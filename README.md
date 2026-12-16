# copilot-orchestrator

**Let a cheaper AI model write your code, and have a second one check it before you get it.**

This project adds ready-made agents to [GitHub Copilot CLI](https://docs.github.com/en/copilot/how-tos/copilot-cli), GitHub's AI coding assistant for the terminal. You install them into your own project with one command, then ask for features and fixes as usual.

## What problem does it solve?

AI models make mistakes that look right: a forgotten edge case, a test that proves nothing, an amount that is rounded wrong. The model that wrote the code often misses its own mistakes. You can use the strongest model for everything, but that costs more, and it makes mistakes too.

Here, one model does the work, and a separate reviewer looks at it without knowing how the first one reasoned:

1. **Claude Sonnet 5.5**, a mid-priced model, writes the code and tests, and runs your checks.
2. **A reviewer** reads the changes and writes its own small tests to try to break them.
3. Sonnet fixes what the reviewer found. Risky fixes, such as those about money or permissions, get a second review.
4. You get a short summary. It should also say what was *not* checked or reviewed.

In one of our tests, the reviewer found that a new refund feature silently rounded amounts with very many digits, instead of rejecting them. All the tests had passed.

## Is it for you?

**Use it if**

- you use Copilot CLI and want a second look at AI-written code before you read it yourself
- you use Claude Opus for most work and want to spend less. In a small test, the everyday mode cost about 29% less than Opus alone
- you often have unfinished work in your project. The agents are told to leave it alone, and the review shows only the new changes

**Don't use it if**

- **you want the lowest price.** Sonnet without a review is cheaper, and fine for small edits that you check yourself
- **you are on Copilot Free or Student** and have no Claude API key. Those plans don't let you choose the model
- **you use Windows, or Copilot only in an editor.** The agents were only tried in the terminal on macOS. The install scripts are tested on macOS and Linux
- **you need a guarantee.** This is a young project with small tests. The agents follow written instructions, and sometimes they don't. You still have to review important code

You don't need to fork it. Fork it only if you want to change the agents' instructions for yourself or your team.

## Quick start

You need [Copilot CLI and a plan or API key](#requirements) that can use Claude Sonnet 5.5.

1. Go to your project and install the agents. The first time, it asks which models to use. Press Enter to keep the recommended ones:

   ```bash
   cd /path/to/project
   ```

   ```bash
   curl -fsSL https://raw.githubusercontent.com/alotfey/copilot-orchestrator/main/install.sh | bash
   ```

2. Optional, but it saves money on every request: fill in `.github/copilot-instructions.md`, which tells the agents how to test and build your project. You can start `copilot` and ask it: *"Fill in .github/copilot-instructions.md for this project."*

3. Start Copilot in the everyday mode. With your own API key, the model is `anthropic/claude-sonnet-5.5`:

   ```bash
   copilot --agent orchestrator-antigravity --model claude-sonnet-5.5
   ```

4. Ask for something, for example: *"Add a discount code to the checkout, with tests."*

After a change, the summary should end with a line like this:

```
REVIEWS: first done; follow-up not needed; open: none; last edit reviewed: yes
```

If something is open, or the last edit wasn't reviewed, look at that part yourself. Not for you? [Uninstalling](#uninstall) removes everything except `copilot-instructions.md`, and that too with `--all`.

## The two modes

| You pick | What happens | Use it for |
|---|---|---|
| `orchestrator-antigravity` 🟣 | Sonnet works, and a second Sonnet reviews | Most work |
| `orchestrator-careful` 🔴 | Sonnet works, and Sonnet and Opus 5.5 both review, because they miss different things | Payments, logins, data migrations. It can cost more than Opus alone |

The reviewers (`reviewer` and `reviewer-opus`, 🔵) have no edit tool. The modes call them, so you don't pick them yourself. [Costs and details](#which-mode)

## What is in this repository?

| Path | What it is |
|---|---|
| `install.sh`, `uninstall.sh` | Add the agents to a project, update them, or remove them |
| `template/.github/` | What gets installed: the agents' instructions, and small scripts that record your project's state before the agents start |
| `tests/` | Tests for the scripts and the instructions |
| `benchmarks/` | The measurements, and what they don't show |

## Requirements

- macOS or Linux
- [GitHub Copilot CLI](https://docs.github.com/en/copilot/how-tos/copilot-cli/set-up-copilot-cli/install-copilot-cli) 1.0.115 or newer. Check with `copilot --version`, update with `copilot update`. This minimum comes from the [CLI changelog](https://github.com/github/copilot-cli/blob/main/changelog.md) (Opus 5.5 arrived in 1.0.89, the fallback model in 1.0.115), not from testing each version
- Perl, only to [choose other models](#choose-your-models). macOS and most Linux systems have it
- A Copilot plan that lets you choose the models. GitHub lists Claude Sonnet 5.5, which is all that `orchestrator-antigravity` needs, from Pro up. `orchestrator-careful` also needs Claude Opus 5.5, so Pro+ or higher. Free and Student only offer Auto, so the agents can't run there. See [GitHub's plans](https://docs.github.com/en/copilot/get-started/plans). Or [use your own Claude API key](#use-your-own-claude-api-key), which is how the agents were tested

## Install

The [quick start](#quick-start) uses the one-line install. You can also clone the repository, and install from there:

```bash
git clone https://github.com/alotfey/copilot-orchestrator.git
cd copilot-orchestrator
./install.sh /path/to/project
```

Or in one line, for a project in another folder:

```bash
curl -fsSL https://raw.githubusercontent.com/alotfey/copilot-orchestrator/main/install.sh | bash -s -- /path/to/project
```

To pin a version, use its tag in both places:

```bash
curl -fsSL https://raw.githubusercontent.com/alotfey/copilot-orchestrator/v1.7.1/install.sh | bash -s -- --ref v1.7.1 /path/to/project
```

Then replace each `TODO` in `.github/copilot-instructions.md` with facts about your project, such as its build, test and lint commands. This saves credits on every run, because the agents stop searching for them. The general rules in the file fit most projects: change or delete what you don't want.

The installer:

- asks which models to use, the first time you install in a project
- adds four agents, three hook files and `copilot-instructions.md` under `.github/`
- never overwrites an existing `copilot-instructions.md`
- asks before replacing agent or hook files that differ (`--force` skips the question)
- deletes agents from older versions (`orchestrator.agent.md`, and `implementer.agent.md` if this project installed it), after asking
- adds `.github/agent-runs.log`, and `.github/agent-review.diff` and `.github/agent-plan.md` from older versions, to your `.gitignore`
- adds a small marker file, `.github/.copilot-orchestrator`, that updates and `uninstall.sh` need
- checks folders and permissions first, and stops before changing anything if a target is read-only or a symbolic link

### Choose your models

The first install in a project asks Copilot which models your account can use, and lets you pick one for each role:

```
Models you can use:
  1. claude-opus-5.5
  2. claude-sonnet-5.5
  3. claude-haiku-5.5

Worker, does the job [Enter = claude-sonnet-5.5, recommended]:
Reviewer, checks every change [Enter = claude-sonnet-5.5, recommended]:
Second reviewer, careful mode only [Enter = claude-opus-5.5, recommended]:
```

Press Enter three times if you are unsure and use only one of the two, a Copilot plan or your own key. To choose again later:

```bash
./install.sh --models /path/to/project
```

Or without a clone:

```bash
curl -fsSL https://raw.githubusercontent.com/alotfey/copilot-orchestrator/main/install.sh | bash -s -- --models /path/to/project
```

- **Only the recommended models were measured.** Don't use a small model as the worker: with Claude Haiku 5.5, both normal test runs skipped the review. It only ran when the request asked for it.
- Careful mode works best with two different models as reviewers. `reviewer-opus` keeps its name if you give it another model.
- A number means exactly that model. `claude-sonnet-5.5` is billed by GitHub and `anthropic/claude-sonnet-5.5` by Anthropic, and updates never switch between them. If you press Enter without an earlier choice, the agents use the recommended model from Copilot if your plan has it, otherwise from your own key.
- Updates keep your choice, and Enter does too. Type `r` to go back to the recommended models. If you commit `.github`, everyone on the project shares it.
- The list needs Perl and Copilot CLI, signed in. It sends no prompt, so it uses no credits, but it leaves an empty session in Copilot's history. If there is no list, you get the recommended models.
- There are no questions with `--force`, or in a script without a terminal, unless you add `--models`.

## Use

From your project folder:

```bash
copilot
```

Then inside Copilot:

```
/model claude-sonnet-5.5
/agent
```

Pick a mode from the `/agent` list. **Never leave `/model` on Auto**: subagents then ignore their own model and use the session's.

You can also start straight in a mode:

```bash
copilot --agent orchestrator-antigravity --model claude-sonnet-5.5
```

```bash
copilot --agent orchestrator-careful --model claude-sonnet-5.5
```

Sonnet is the right choice in both modes: it does the work, and `reviewer-opus` runs on Opus by itself. If you start with another model, the agents switch to the worker model you chose when installing, which is Sonnet unless you changed it.

Both modes also answer questions, explain code and write plans without changing files. Just ask.

### Use your own Claude API key

Anthropic bills you directly. A key you added in the Copilot desktop app is not shared with Copilot CLI, so set it up once here:

1. Save the key in the macOS Keychain. The command asks for it, so it stays out of your shell history:

   ```bash
   security add-generic-password -U -a "$USER" -s copilot-anthropic -w
   ```

2. Create `~/.copilot/providers.json`. Keep the name `anthropic` and the model ids, because the agents look for them:

   ```json
   {
     "providers": [
       {
         "name": "anthropic",
         "type": "anthropic",
         "baseUrl": "https://api.anthropic.com",
         "apiKeyCommand": "security find-generic-password -s copilot-anthropic -w"
       }
     ],
     "models": [
       { "provider": "anthropic", "id": "claude-opus-5.5", "wireModel": "claude-opus-5-5" },
       { "provider": "anthropic", "id": "claude-sonnet-5.5", "wireModel": "claude-sonnet-5-5" }
     ]
   }
   ```

   On Linux, use a command that prints your key.

3. Restart Copilot, and write `anthropic/claude-sonnet-5.5` wherever this page says `claude-sonnet-5.5`.

Copilot doesn't count credits for these models, so don't rely on `/limits`. Set a spend limit in the Claude Console instead.

### Which mode?

| Pick | When | Cost vs Opus alone, v1.6.0 | v1.3.0 |
|---|---|---|---|
| `orchestrator-antigravity` | Most work: features, fixes, tests, refactors | about 29% less (4 runs, 3 tasks) | 51% less |
| `orchestrator-careful` | Mistakes are costly: payments, authentication, data migrations, or code with few tests | about 49% **more** (1 run, concurrent code) | 27% less |

The two versions were tested on different tasks, and these are very small samples, so they are no promise. Most of the cost of careful mode is the two kinds of review: $0.55 of $0.82 in that run. [Details](benchmarks/README.md)

## What was measured

The design was tuned on other tasks first. These three were kept back until the end, so it could not be fitted to them: a request batcher in Go, appointments with clock changes in Python, and JSON merge patches in JavaScript. December 2026, estimated from token counts at Anthropic's list prices, average per task.

| Setup | Cost of all three | Time | Runs |
|---|---|---|---|
| Opus 5.5 alone | $2.03 | 580 s | 3 |
| `orchestrator-antigravity` | $1.00 | 455 s | 8 |
| `orchestrator-careful` | $1.48 | 680 s | 3 |

**The agents now cost more than in this table**, because risky fixes get a second review. In a small test with three tasks, `orchestrator-antigravity` cost about 29% less than Opus alone, and `orchestrator-careful` cost about half more than Opus alone on its one task, which was all concurrent code. [The data, and what it doesn't show](benchmarks/README.md), such as reviews that couldn't run their own tests.

**Mistakes.** 73 hidden tests checked these results. The only failures were times in formats that the task didn't clearly forbid: Opus alone accepted six of them, and antigravity mode one, in one of its three runs of that task. In nine earlier tasks, Opus alone made a real mistake in 3 of 18 runs, and Sonnet alone in 2 of 18. The reviewers exist to catch those: the review method was built on such mistakes, and careful mode uses two models because in testing each missed one that the other found.

These numbers are for the recommended models. [Other models](#choose-your-models) can do worse.

**This is a first signal, not proof.** The samples are small, your projects differ, and there may be mistakes nobody found. No setup can promise zero mistakes. [Check your own numbers](#check-your-savings).

## Check your savings

- `/usage` shows tokens and credits per model. Most tokens should be on Sonnet.
- To compare with Opus alone, run the same task twice from the same commit: once as below, and once without `--agent` and with `--model claude-opus-5.5`. Each run writes its credits per model and per agent to a file (`totalNanoAiu` divided by 1,000,000,000 is the credits; with your own key it is 0, so use the token counts):

  ```bash
  copilot --agent orchestrator-antigravity --model claude-sonnet-5.5 --usage-output-file usage.json
  ```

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

If the log, plan or diff file exists, it stays, along with its `.gitignore` line.

## Troubleshooting

- **An install or uninstall failed:** fix the problem it names and run it again. If something fails or you press Ctrl-C, both scripts put your files back as they were. Only a hard stop, such as a power cut, can prevent that. Your originals are then in a `.github/.copilot-orchestrator-…/old` folder.
- **`.gitignore` is not plain text:** save it as UTF-8. Git can't read it in UTF-16 either.
- **The marker has content this project didn't write:** move your own text out of `.github/.copilot-orchestrator` and run it again.
- **`Model "claude-sonnet-5.5" is not available`:** your plan doesn't let you choose it, see [Requirements](#requirements). With your own key, the name is `anthropic/claude-sonnet-5.5`. Auto is not a way around this.
- **Model not found:** run the installer again with `--models` and pick one from the list.
- **`reviewer-opus` won't start:** it uses `model-policy: "required"`, so Copilot refuses to run it if Opus isn't available, instead of quietly reviewing with another model. Pick another model for it with `--models`.
- **Changes to an agent file have no effect:** restart Copilot. It only loads agents at start.
- **Copilot prints "unknown fields ignored":** update these agents first, then Copilot with `copilot update`. Don't skip this warning: if a model setting is ignored, the review can run on the wrong model.
- **The summary says a probe was blocked:** Copilot or you denied a command, so the reviewer only read the code. In languages such as Go, the reviewer needs a temp folder for its own tests. Run the tests it names yourself, or allow the command next time.
- **The reviewer keeps finding a lot:** raise `reasoning-effort` in the orchestrator's file from `medium` to `high`. It costs more.

### Your uncommitted work

Before the agents change anything, `.github/hooks/snapshot.sh` records the state of your project, so the review covers only what changed after that, even in files you were already editing. The diff it reviews is saved in a new file in your system's temp folder, which only you can open and which your system deletes later. Anything you edit while the agents are working shows up in the review too, because git can't tell who made a change. The script doesn't stage or change your files. Files that git ignores don't show up, so Sonnet is told to give the reviewers those changes separately, with secret values hidden. Changes that git's settings would hide do show up, such as in files marked `assume-unchanged`. Without a git repo there is no snapshot, and it is told to give them the old and new lines instead. The script stores a copy of new files that aren't ignored inside `.git` until git cleans up, so keep secrets in `.gitignore`.

The agents are told to leave your edits alone. That is an instruction, not a guarantee, so commit first if the work matters.

### Two sessions at once

Give each session its own [git worktree](https://git-scm.com/docs/git-worktree). Two sessions in one folder would edit the same files, and each review would show the changes of both.

### Your edits to the agent files

An update replaces any edits you make to the agent files, after asking. To change only the models, use `--models`, which updates keep.

## Development

`tests/test.sh` tests both scripts in a temp folder, with a stand-in for Copilot. It needs Ruby. `ruby tests/check-template.rb` checks the agents and hooks, then breaks copies of them to prove the checks work. It reads the files only, so it can't show that a model follows them. `ruby tests/check-review.rb reply.txt` finds contradictions in a reviewer's reply that you saved. CI runs the tests on macOS and Ubuntu, along with shellcheck.

## References

| Choice in the files | Source |
|---|---|
| Files in `.github/agents/` named `<name>.agent.md`, restart to reload, pick with `/agent` or `--agent` | Create custom agents [4] |
| `model` as a list, `model-policy`, `reasoning-effort` | The changelog inside Copilot CLI (1.0.83 and 1.0.88), checked with 1.0.126. The CLI command reference [5] lists `models`, `modelPolicy` and `reasoningEffort`, but 1.0.126 ignores those |
| `infer`, `include-custom-instructions` | CLI command reference [5] |
| A session on Auto makes subagents ignore their model; a required policy refuses instead of substituting | CLI command reference [5] |
| Reports of subagents ignoring their declared model, which is why the files use `model-policy: "required"` | github/app issue [6]; microsoft/vscode issue [7] |
| `infer: false` on the orchestrators, so they are never called as subagents | CLI command reference [5] |
| Tool names `read`, `edit`, `search`, `execute`, `agent`, `todo` | Custom agents configuration [8] |
| Build and test commands in `.github/copilot-instructions.md`; explore, plan, code, verify; never commit secrets | Best practices [9] |
| `/usage`, `/subagents`, `/limits set max-ai-credits` | CLI command reference [5]; Set an AI credit limit [10] |
| `subagentStart` and `subagentStop` hooks | Hooks reference [11] |
| Model availability | Supported AI models [12] |
| Prices: Opus 5.5 $4/$20 and Sonnet 5.5 $2/$10 per 1M tokens in/out | Models and pricing [13] |
| Installing the CLI | Installing Copilot CLI [14] |

Not from a source: one model working alone with a separate review, the reviewer's written list of how each called function can fail, its test script, the review format and the colored tags. The first three came from testing.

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
