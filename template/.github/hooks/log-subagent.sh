#!/usr/bin/env bash
# Logs every subagent hand-off (time, start or stop, agent name) to .github/agent-runs.log.
# Usage (called by the hook): log-subagent.sh start|stop   (event JSON arrives on stdin)
# Only the name is kept: stop events carry the agent's full response, which can be long or private.
event="${1:-event}"
agent="$(tr '\n\r\t' '   ' | grep -oE '"agentName" *: *"[^"\\]*"' | head -n 1 | cut -d '"' -f 4)"
github="$(cd "$(dirname "$0")/.." && pwd -P)" # not the current folder, which may be a subfolder
printf '%s %-5s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$event" "${agent:-unknown}" >> "$github/agent-runs.log"
exit 0
