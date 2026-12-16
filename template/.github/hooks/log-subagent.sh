#!/usr/bin/env bash
# Logs every subagent hand-off with a timestamp to .github/agent-runs.log.
# Usage (called by the hook): log-subagent.sh start|stop   (event JSON arrives on stdin)
event="${1:-event}"
payload="$(cat | tr -d '\n')"
mkdir -p .github
printf '%s %-5s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$event" "$payload" >> .github/agent-runs.log
exit 0
