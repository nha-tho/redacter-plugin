#!/usr/bin/env bash
# Run guard.py, the redacter plugin's PreToolUse hook, on the plugin's folders
# (plugin/folders.sh). The published plugin runs it with the Python of the
# release it installed (plugin/release.sh). guard.py uses only the standard
# library, so until that release is installed here (still installing, failed,
# or never: in a cloud session linked to the user's computer, the server runs
# there and this hook here) it runs with the system's Python 3.9 or later, and
# only with neither is every call denied. In this repository it runs with any
# Python uv finds. guard.py writes each decision to
# LOGS/guard.log; a call this script denies itself is logged here.
#
#   guard.sh  < tool call (JSON)
#
# Like scripts/redacter-mcp.sh, uv is also looked for where its installer puts
# it, since Claude Desktop starts with a minimal PATH. If the guard can't run
# (no uv, no Python, a crash) the call is denied: a hook that fails or times
# out lets the call through, so a guard that can't run must say no itself.
# uv may not download a Python here, which could pass the hook's timeout; the
# server's first start installs one.
set -uo pipefail

deny() {
  # Only into a logs folder that exists: one made here would count as a folder
  # to guard, as in a cloud session's home (guard.py's `present`).
  if [ -n "${REDACTER_LOGS:-}" ] && [ -d "$REDACTER_LOGS" ]; then
    printf '%s ? blocked: guard could not run (%s)\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" \
      >>"$REDACTER_LOGS/guard.log" 2>/dev/null
  fi
  printf '{"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": "Blocked by the redacter plugin: its guard could not run (%s). Tell the user, who can install it or disable the redacter plugin."}}\n' "$1"
  exit 0
}

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../folders.sh
. "$here/../folders.sh" || deny "its folders file is missing"
# shellcheck source=../release.sh
. "$here/../release.sh" || deny "its release file is missing"

export REDACTER_GUARD_LOG="$REDACTER_LOGS/guard.log"
guard_with() {
  if out="$("$1" -I "$here/guard.py" "$REDACTER_SOURCE" "$REDACTER_ROOT" "$REDACTER_WORDS" "$REDACTER_LOGS" "$REDACTER_RESTORED")"; then
    printf '%s' "$out"
    exit 0
  fi
  deny "its Python failed"
}

# A system Python 3.9 or later, or nothing. On macOS without the Command Line
# Tools, /usr/bin/python3 is a stub that opens an install dialog and could pass
# the hook's timeout, which lets the call through: it is skipped then.
system_python() {
  local name py
  for name in python3 python; do
    py="$(command -v "$name" 2>/dev/null)" || continue
    if [ "$(uname -s)" = Darwin ] && [ "$py" = /usr/bin/python3 ] &&
      ! xcode-select -p >/dev/null 2>&1; then
      continue
    fi
    if "$py" -I -c 'import sys; sys.exit(sys.version_info < (3, 9))' 2>/dev/null; then
      printf '%s' "$py"
      return 0
    fi
  done
  return 1
}

if [ -z "$REDACTER_FROM_SOURCE" ]; then
  if [ -f "$REDACTER_READY" ]; then
    guard_with "$REDACTER_PYTHON"
  fi
  # Not installed here: the system's Python guards the folders instead, so
  # other calls aren't denied while the release installs, or in a cloud
  # session where it never does.
  if py="$(system_python)"; then
    guard_with "$py"
  fi
  # Failed and not being tried again: say why, since this denies every call
  # until the user disables the plugin or a new session's install works.
  if [ -f "$REDACTER_FAILED" ] && [ ! -L "$REDACTER_LOCK" ]; then
    deny "Redacter couldn't be installed: $(head -c 300 "$REDACTER_FAILED" | tr '\n' ' ' | tr -d '"\\\000-\037'). The user can disable the redacter plugin, or start a new session to try again"
  fi
  deny "Redacter is still being installed, which takes a few minutes on the first start; its progress is in the logs folder's server.log"
fi

if ! command -v uv >/dev/null 2>&1; then
  for dir in "$HOME/.local/bin" "$HOME/.cargo/bin" /opt/homebrew/bin /usr/local/bin; do
    if [ -x "$dir/uv" ]; then
      PATH="$dir:$PATH"
      break
    fi
  done
fi
command -v uv >/dev/null 2>&1 || deny "it needs uv, https://docs.astral.sh/uv/"

if out="$(UV_PYTHON_DOWNLOADS=never uv run --quiet --offline --no-project --python '>=3.9' python "$here/guard.py" "$REDACTER_SOURCE" "$REDACTER_ROOT" "$REDACTER_WORDS" "$REDACTER_LOGS" "$REDACTER_RESTORED")"; then
  printf '%s' "$out"
  exit 0
fi
deny "it needs Python 3.9 or later, which the redacter server's first start installs"
