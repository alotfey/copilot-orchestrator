# Changelog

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
