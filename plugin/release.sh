# The Redacter release the macOS/Linux plugin runs, read by plugin/server.sh,
# plugin/install.sh and plugin/hooks/guard.sh: the twin of plugin/build.ps1.
#
# In this repository the plugin runs the source with the user's uv
# (scripts/redacter-mcp.sh), and REDACTER_FROM_SOURCE is set. In the public
# repository, which has no source, it runs the release of its own version
# instead: install.sh downloads a pinned uv, makes a Python environment in
# REDACTER_ENV and installs the release's redacter wheel there, with every
# package pinned by hash (redacter-VERSION-requirements.txt). Nothing needs to
# be installed first (ADR-0027).
#
# Bash 3.2, as on macOS: no associative arrays, no ${var,,}.

plugin_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [ -f "$plugin_root/pyproject.toml" ]; then
  REDACTER_FROM_SOURCE=1
  REDACTER_VERSION="$(sed -n 's/^version = "\([^"]*\)"/\1/p' "$plugin_root/pyproject.toml" | head -n 1)"
else
  REDACTER_FROM_SOURCE=
  # The redacter entry's version in the public marketplace.json, which
  # scripts/publish-plugins.sh writes one key to a line. No Python or jq: a
  # Mac may have neither.
  REDACTER_VERSION="$(awk '
    /"name": "redacter-windows"/ { mine = 0 }
    /"name": "redacter"/ { mine = 1 }
    mine && /"version":/ { gsub(/.*"version": *"|".*/, ""); print; exit }
  ' "$plugin_root/.claude-plugin/marketplace.json")"
fi

# Where the environments live, one per version, beside the uv and Python they
# were made with and uv's download cache.
case "$(uname -s)" in
  Darwin) REDACTER_PLUGIN_DATA="$HOME/Library/Application Support/Redacter/plugin" ;;
  *) REDACTER_PLUGIN_DATA="${XDG_DATA_HOME:-$HOME/.local/share}/Redacter/plugin" ;;
esac
REDACTER_ENVS="$REDACTER_PLUGIN_DATA/envs"
REDACTER_ENV="$REDACTER_ENVS/$REDACTER_VERSION"
REDACTER_PYTHON="$REDACTER_ENV/bin/python"
# Written last, once everything is installed: an environment without it is
# half made and is made again.
REDACTER_READY="$REDACTER_ENV/.ready"
# While an install runs: a link to its process id (install.sh).
REDACTER_LOCK="$REDACTER_ENVS/$REDACTER_VERSION.lock"
# Why the last install failed, so the guard can say so; the next start tries
# again.
REDACTER_FAILED="$REDACTER_ENVS/$REDACTER_VERSION.failed"

# Why this system can't run the release, or nothing. Every package must have a
# wheel for it, since nothing is built from source: PySide6 6.12's need macOS
# 14 on Apple Silicon, and glibc 2.34 (x86_64) or 2.39 (ARM64) on Linux; and
# cryptography has none for Intel Macs.
redacter_system_problem() {
  local need have major minor
  case "$(uname -s)/$(uname -m)" in
    Darwin/arm64)
      have="$(sw_vers -productVersion 2>/dev/null || echo 0)"
      major="${have%%.*}"
      [ "$major" -ge 14 ] 2>/dev/null || echo "it needs macOS 14 or later, and this is macOS $have"
      return 0
      ;;
    Darwin/*) echo "it needs a Mac with Apple Silicon"; return 0 ;;
    Linux/x86_64) need=34 ;;
    Linux/aarch64 | Linux/arm64) need=39 ;;
    *) echo "it doesn't run on $(uname -s) on $(uname -m)"; return 0 ;;
  esac
  have="$(getconf GNU_LIBC_VERSION 2>/dev/null | awk '{print $2}')"
  if [ -z "$have" ]; then
    echo "it needs a Linux with glibc (2.$need or later)"
    return 0
  fi
  major="${have%%.*}"
  minor="${have#*.}"
  minor="${minor%%.*}"
  if [ "$major" -lt 2 ] || { [ "$major" -eq 2 ] && [ "$minor" -lt "$need" ]; }; then
    echo "it needs glibc 2.$need or later, and this system has $have"
  fi
  return 0
}

# The uv that installs the environment, pinned with the SHA-256 its release
# publishes for each system, so a changed download is refused. To move to a
# newer uv, change the version and copy each uv-TARGET.tar.gz.sha256 from
# https://github.com/astral-sh/uv/releases.
REDACTER_UV_VERSION=0.11.7
redacter_uv_target() {
  case "$(uname -s)/$(uname -m)" in
    Darwin/arm64) echo "aarch64-apple-darwin 66e37d91f839e12481d7b932a1eccbfe732560f42c1cfb89faddfa2454534ba8" ;;
    Linux/x86_64) echo "x86_64-unknown-linux-gnu 6681d691eb7f9c00ac6a3af54252f7ab29ae72f0c8f95bdc7f9d1401c23ea868" ;;
    Linux/aarch64 | Linux/arm64) echo "aarch64-unknown-linux-gnu f2ee1cde9aabb4c6e43bd3f341dadaf42189a54e001e521346dc31547310e284" ;;
    *) return 1 ;;
  esac
}
REDACTER_UV="$REDACTER_PLUGIN_DATA/uv/$REDACTER_UV_VERSION/uv"

# The release's files, each with a .sha256 beside it. REDACTER_RELEASE_URL
# replaces the release's address, to try a release before it is published
# (a folder works too: file:///path).
REDACTER_RELEASE="${REDACTER_RELEASE_URL:-https://github.com/nha-tho/redacter-plugin/releases/download/v$REDACTER_VERSION}"
REDACTER_WHEEL="redacter-$REDACTER_VERSION-py3-none-any.whl"
REDACTER_REQUIREMENTS="redacter-$REDACTER_VERSION-requirements.txt"
