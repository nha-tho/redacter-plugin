#!/usr/bin/env bash
# Start the redacter plugin's MCP server on its folders (plugin/folders.sh).
#
# In this repository it runs the source with uv (scripts/redacter-mcp.sh). The
# published plugin runs the release of its own version (plugin/release.sh): on
# the first start, plugin/install.sh installs it, in the background so it goes
# on if the client stops waiting, and this waits for it.
#
# SOURCE is created if it is missing, so the server starts with nothing to
# serve rather than failing; documents put there later are picked up by its
# background checks. The words folder is created too, for the user's word
# lists; the server reads them again whenever one changes. Everything the
# server writes to stderr also goes to LOGS/server.log, each line with the
# time, since Claude Desktop keeps no log for a plugin's server. stdout is the
# MCP channel: nothing here writes to it.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=folders.sh
. "$here/folders.sh"
# shellcheck source=release.sh
. "$here/release.sh"

mkdir -p "$REDACTER_SOURCE" "$REDACTER_WORDS"

# The log is best effort: one that can't be written never stops the server,
# whose own messages would fail once nothing reads its stderr.
log="$REDACTER_LOGS/server.log"
mkdir -p "$REDACTER_LOGS" 2>/dev/null || log=/dev/null
# Start a new log past 5 MB, keeping the one before.
rotate() {
  if [ -f "$log" ] && [ "$(wc -c <"$log")" -gt 5000000 ]; then
    mv -f "$log" "$log.1"
  fi
}
# date, not printf %(...)T: macOS's bash 3.2 doesn't have it. The size is
# checked again every 100 lines, since the server can run for weeks.
exec 2> >(
  set +e
  trap '' PIPE
  rotate 2>/dev/null
  n=0
  while IFS= read -r line; do
    n=$((n + 1))
    if [ $((n % 100)) -eq 0 ]; then rotate 2>/dev/null; fi
    printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$line" 2>/dev/null >>"$log"
    printf '%s\n' "$line" >&2
  done
)
args=("$REDACTER_SOURCE" "$REDACTER_ROOT" --sessions --terms-dir "$REDACTER_WORDS" --restored-dir "$REDACTER_RESTORED")
if [ -n "$REDACTER_FROM_SOURCE" ]; then
  exec bash "$here/../scripts/redacter-mcp.sh" "${args[@]}"
fi

if [ ! -f "$REDACTER_READY" ]; then
  echo "redacter-plugin: first start: installing Redacter $REDACTER_VERSION. This takes a few minutes; if Claude stops waiting, start a new session once server.log says it is ready." >&2
  # A process group of its own (job control, set -m), so it goes on when the
  # client stops this script's group; nohup, so a hangup doesn't stop it.
  set -m
  nohup bash "$here/install.sh" </dev/null >/dev/null 2>&1 &
  installer=$!
  set +m
  while [ ! -f "$REDACTER_READY" ]; do
    # Done without it, and no other start's install still going: it failed.
    if ! kill -0 "$installer" 2>/dev/null && [ ! -f "$REDACTER_READY" ] && [ ! -L "$REDACTER_LOCK" ]; then
      echo "redacter-plugin: Redacter couldn't be installed ($(cat "$REDACTER_FAILED" 2>/dev/null || echo "the reason is in $REDACTER_LOGS/server.log"))" >&2
      exit 1
    fi
    sleep 2
  done
fi
exec "$REDACTER_PYTHON" -m redacter.mcp_server.server "${args[@]}"
