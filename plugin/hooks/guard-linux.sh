#!/bin/sh
# The redacter-windows plugin's second PreToolUse hook: run the guard in a
# linked cloud session, on Linux, where guard.ps1 can't start. Elsewhere it says
# nothing, as guard.ps1 decides. Its command in .claude-plugin/marketplace.json
# must be valid in sh and in PowerShell (ADR-0032).
[ "$(uname -s)" = Linux ] || exit 0
exec bash "$(dirname "$0")/guard.sh"
