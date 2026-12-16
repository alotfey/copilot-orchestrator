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
