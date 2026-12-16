# How the numbers in the README were made

`v1.3.0.csv` has one line per run: token counts from Copilot's usage files, the estimated cost, the time and the test results. All runs were made on 16 December 2026 with one Claude API key.

- **Cost** is an estimate, not an invoice: token counts times Anthropic's list prices per 1M tokens, for fresh input, cache reads, 5-minute cache writes and output. Sonnet 5.5 is $2, $0.10, $2.50 and $10. Opus 5.5 is $4, $0.20, $5 and $20. Copilot reported no credits for these runs.
- **Totals** are the average per task, then the sum of the three tasks. The runs per task are not equal: antigravity mode had three in Go, three in Python and two in JavaScript.

| Setup | Runs | Cost | Seconds | Hidden tests |
|---|---|---|---|---|
| `opus-alone` (high effort) | 3 | $2.0346 | 580 | 67 of 73 |
| `antigravity-f1` and `-f2` | 8 | $0.9973 | 455 | 205 of 206 |
| `careful-c1` | 3 | $1.4848 | 680 | 73 of 73 |
| `previous` (Opus as the reviewer) | 3 | $1.2067 | 347 | 73 of 73 |

## What these runs don't show

- **They are not runs of the current files.** Only the two `f2` runs used the everyday mode that v1.3.0 shipped. `f1` and `c1` came before the rule that gives every check a time limit. `c1` ran under the name `orchestrator-antigravity`. Later versions changed the instructions, see the next section.
- **The baseline was missing in 3 of the 11 runs of the two modes** (`baseline` column). In two, the first command was denied, and in one, the snapshot came after the edits, so the saved diff was empty. The reviewers then read the files directly.
- **6 of the 14 reviews could not run their own test script**: all five in Go and one in JavaScript. The runs had a short list of allowed commands and nobody to approve others.
- **The Go tests leave one case open.** If a caller's context ends just before `Close()`, all six Go results still call the loader. The task said that a batch isn't loaded once every caller "has given up", but not whether that means the moment the context ends or the moment the caller notices. The scores above don't count this.
- The samples are small. Differences of a few seconds or cents mean nothing.

## A small test of the instructions after v1.4.0

Six runs on the same day, $1.71 in total, to see whether the agents follow the new instructions. They are too few to compare costs, and the wording still changed a little between the runs and after the last one. They are not part of the numbers above.

| Task | Mode | Cost | Seconds | Hidden tests |
|---|---|---|---|---|
| "Review this file and tell me what to change" | antigravity | $0.07 | 17 | no file changed |
| `python-booking` | antigravity | $0.38 | 133 | 43 of 44 (accepted the time `24:00`) |
| `go-batcher` | antigravity | $0.29, $0.21, $0.25 | 117, 91, 107 | 16 of 16 in each run |
| `js-merge-patch` | careful | $0.51 | 139 | 13 of 13 |

- **Followed:** every coding run had a snapshot from before the first edit, a new review file and checks with their real exit status. Every summary named the reviewers' own tests that were blocked (4 of 6 reviews), and the changes that nobody reviewed.
- **Not followed:** in two Go runs, a fix in concurrent code should have had a short second review and didn't. In one run, the agent coded an optional note after the review. It said so each time. The wording was changed, but **no run has shown the second review yet**.
- **Reviewed less than it sounds:** in two Go runs, the reviewer only listed the names of the new tests. One of them still said PASS, and the agent reported a passed review. In all three Go runs, the agent skipped its own test script with boundary values, and only one summary said so.
- **A wrong claim:** the third Go run said that a `load` that calls `runtime.Goexit()` no longer leaves callers waiting. It still does. The fix was in concurrent code and nobody reviewed it.
- **Missed by the 16 hidden tests:** in the first two Go runs, `panic(nil)` in `load` returns "key not found" instead of an error, which the task asked for. One reviewer saw it and called it a side note. The scores above are unchanged, because these two checks were added later.

The instructions were changed again after this, to close these gaps. The next section tests them.

## A small test of the second review

Five runs on the same day, $2.28 in total, after the instructions were changed to close those gaps. The wording still changed a little between the runs. "Opus alone" is the average of earlier runs of the same task: one for Go, two each for the others.

| Task | Mode | Cost | Opus alone | Seconds | Hidden tests | Second review |
|---|---|---|---|---|---|---|
| `go-batcher` | antigravity | $0.34 and $0.38 | $0.55 | 126 and 162 | 16 of 16 in each run | yes, in both |
| `go-batcher` | careful | $0.82 | $0.55 | 213 | 16 of 16 | yes, passed |
| Refunds in a Python shop | antigravity | $0.57 | $0.69 | 213 | 40 of 40 | yes, passed |
| A bug in a project with uncommitted edits | antigravity | $0.17 | $0.30 | 63 | 8 of 8 | not needed |

- **The second review works.** All four runs with fixes in risky code did it, and it covered only the fixes. In one Go run, the reviewer's own test showed that a fix for `runtime.Goexit()` didn't work, the same kind of mistake that got through before. The run without risky fixes skipped it.
- **All reviewers read all changes**, and both modes passed the added `panic(nil)` check in all three Go runs. The case with `Close()` described above still isn't handled in any of them.
- **The uncommitted edits stayed as they were**, also the staged ones.
- **Still not perfect.** In the first Go run, the second reviewer called a hang after `runtime.Goexit()` a side note, and the agent left it in and told the user. In the second, the last fix came after the one allowed follow-up, so nobody reviewed it, and the summary said so.
- **It costs more.** Over the three tasks, antigravity mode cost about 29% less than Opus alone, not 51% as in v1.3.0's test of other tasks. Careful mode cost more than Opus alone.
- For the last three runs, the reviewers were allowed to use temp folders, and their own tests ran. Without that, all of them were blocked in Go.

## A small test of the instructions after v1.6.0

Five runs on the same day, $1.51 in total. All could use temp folders. One line about the probe changed between the third and the fourth run.

| Task | Mode | Cost | Seconds | Result |
|---|---|---|---|---|
| `go-batcher` | antigravity | $0.36 | 142 | 16 of 16 hidden tests |
| `go-batcher` | careful | $0.86 | 340 | 16 of 16 hidden tests |
| Read lines that the first review missed, no fixes | `reviewer` alone | $0.18, then $0.05 | 81, then 19 | read exactly those lines |
| A planted mistake in files whose changes git hides | `reviewer` alone | $0.05 | 19 | found it |

- **Both Go runs did the second review**, only on the fixes, and ended with the new line about which reviews ran. In careful mode, that review found two problems in the new tests. The agent fixed them, and said that nobody reviewed this last edit.
- **The hidden mistake** was the deletion of a check that existed only in uncommitted work. The reviewer found it with the two IDs in the list. The last commit doesn't have that work.
- **The last two rows are not complete runs.** The reviewer was started directly, with a request written by hand. No agent has needed a second review only for unread parts yet.
- Reading missed lines first cost $0.18, because the reviewer also ran a full test script. The instructions now say that it isn't needed, and the repeat cost $0.05. It still ran the project's tests and called that a partial probe.
- The costs agree with the earlier test: antigravity mode is cheaper than Opus alone ($0.55 for this task), careful mode is more expensive.
- `tests/check-review.rb` flagged two of the eight replies for a defect under NOTES. Both were false alarms: a test that would catch a hang, and a deadlock that can't happen with the project's Go version. The agent left that second note out of its summary.
