# Project instructions

Every agent reads this file on every request, so keep it short and true. Replace each TODO, or delete its line. Agents: skip lines that still say TODO, and look in the project instead (README, package.json, Makefile, CI files).

To fill it in quickly, ask Copilot: "Fill in .github/copilot-instructions.md for this project. Write only what you find in its files, run the test command to check it, and delete the lines that don't apply." Read the result, then delete this paragraph.

## About

- What it does: TODO, e.g. an online shop API for small stores
- Built with: TODO, e.g. Python 3.13, Django 5, PostgreSQL

## Commands (from the project folder)

- Install: TODO, e.g. `npm ci` or `pip install -r requirements.txt`
- Build: TODO, e.g. `npm run build` or `go build ./...`
- All tests: TODO, e.g. `npm test`, `pytest -q` or `go test ./...`
- One test file: TODO, e.g. `pytest -q tests/test_orders.py`
- Lint, format and type check: TODO, e.g. `npm run lint && npx tsc --noEmit`

## Where things are

- Code: TODO, e.g. `src/`, one folder per feature
- Tests: TODO, e.g. `tests/`, named `test_*.py`
- Never edit by hand: TODO, e.g. generated files, `vendor/`, database migrations that were already released

## Rules

- Follow the style, names and error handling of the code around your change.
- Use what the project already has. Add a dependency only if the task needs it, and say so.
- Check input from users, files and other services where it enters the code.
- A bug fix comes with a test that fails without it.
- Your own rules: TODO, e.g. store money in cents, show error messages in German

## A task is done when

- The build, the lint and the related tests pass.
- The README and other docs still match, if the behavior changed.
- No password, key or token is in any file.
