#!/usr/bin/env bash
# Install the Redacter release the macOS/Linux plugin runs (plugin/release.sh):
# the twin of plugin/install.ps1. plugin/server.sh starts it in the background
# on the first start, so it goes on if the client stops waiting for the server;
# the next start then finds it.
#
# 1. uv, the pinned version, checked against its SHA-256 in release.sh.
# 2. The release's wheel and requirements, each checked against the .sha256
#    published beside it.
# 3. A Python 3.13 environment that uv downloads, with every package from
#    the requirements, each checked against its hash there, and no package
#    built from source; then the wheel.
#
# Only one runs at a time (envs/VERSION.lock, a link to its process id). The
# environment is marked ready last; one that isn't is removed and made again.
# A failure is written to envs/VERSION.failed, which the guard reports; the
# next start tries again. Once it is ready, the environments of other versions
# are removed, unless something still runs them. Every step goes to
# LOGS/server.log.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=folders.sh
. "$here/folders.sh"
# shellcheck source=release.sh
. "$here/release.sh"

log() {
  { mkdir -p "$REDACTER_LOGS" &&
    printf '%s redacter-plugin: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" \
      >>"$REDACTER_LOGS/server.log"; } 2>/dev/null || true
}

[ -f "$REDACTER_READY" ] && exit 0
if [ -n "$REDACTER_FROM_SOURCE" ]; then
  log "install.sh is for the published plugin: this one runs the source with uv"
  exit 1
fi

envs="$REDACTER_ENVS"
lock="$REDACTER_LOCK"
mkdir -p "$envs"
# A link made with the process id in it: making it is atomic, so it never
# exists without the id, and only one start can make it.
if ! ln -s "$$" "$lock" 2>/dev/null; then
  other="$(readlink "$lock" 2>/dev/null || true)"
  if [ -n "$other" ] && kill -0 "$other" 2>/dev/null; then exit 0; fi
  # Its process is gone: take it over.
  rm -f "$lock"
  ln -s "$$" "$lock" 2>/dev/null || exit 0
fi
work="$(mktemp -d "$envs/.download.XXXXXX")"
trap 'rm -f "$lock"; rm -rf "$work"' EXIT
rm -f "$REDACTER_FAILED"

fail() {
  log "couldn't install Redacter $REDACTER_VERSION: $1"
  printf '%s\n' "$1" >"$REDACTER_FAILED" 2>/dev/null || true
  exit 1
}

problem="$(redacter_system_problem)"
[ -z "$problem" ] || fail "$problem"

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

# Downloads $1 to $2 and checks it against the SHA-256 $3.
fetch() {
  curl --fail --location --silent --show-error --retry 3 --output "$2" "$1" ||
    fail "couldn't download $1"
  local actual
  actual="$(sha256 "$2")"
  [ "$actual" = "$3" ] ||
    fail "$1 doesn't match its SHA-256 (expected $3, got $actual)"
}

# The SHA-256 the release publishes beside $1.
published_sha256() {
  curl --fail --location --silent --show-error --retry 3 "$REDACTER_RELEASE/$1.sha256" |
    awk '{print $1; exit}' || true
}

log "first start: installing Redacter $REDACTER_VERSION into $REDACTER_ENV. This takes a few minutes."

# 1. uv
if [ ! -x "$REDACTER_UV" ]; then
  target="$(redacter_uv_target)" || fail "there is no uv for $(uname -s) on $(uname -m)"
  set -- $target
  log "downloading uv $REDACTER_UV_VERSION ($1)"
  fetch "https://github.com/astral-sh/uv/releases/download/$REDACTER_UV_VERSION/uv-$1.tar.gz" \
    "$work/uv.tar.gz" "$2"
  tar -xzf "$work/uv.tar.gz" -C "$work" || fail "couldn't unpack uv"
  mkdir -p "$(dirname "$REDACTER_UV")"
  mv -f "$work/uv-$1/uv" "$REDACTER_UV"
fi

# 2. The release's files
for f in "$REDACTER_WHEEL" "$REDACTER_REQUIREMENTS"; do
  expected="$(published_sha256 "$f")"
  [ -n "$expected" ] || fail "the release has no $f.sha256 at $REDACTER_RELEASE"
  log "downloading $f"
  fetch "$REDACTER_RELEASE/$f" "$work/$f" "$expected"
done

# 3. The environment. Its own Python, cache and settings, so nothing the user
# has (another Python, a uv.toml, a package index) changes what is installed.
# The cache is deleted with the download folder at the end (about 200 MB): the
# environment's files are links to it or clones of it, so they stay.
export UV_CACHE_DIR="$work/cache"
export UV_PYTHON_INSTALL_DIR="$REDACTER_PLUGIN_DATA/python"
export UV_PYTHON_PREFERENCE=only-managed
export UV_NO_CONFIG=1
export UV_NO_PROGRESS=1
unset UV_INDEX_URL UV_EXTRA_INDEX_URL UV_DEFAULT_INDEX UV_INDEX PIP_INDEX_URL
rm -rf "$REDACTER_ENV"
log "making the Python environment"
"$REDACTER_UV" venv --quiet --python 3.13 "$REDACTER_ENV" 2>>"$work/uv.log" ||
  fail "uv couldn't make the environment: $(tail -n 3 "$work/uv.log" | tr '\n' ' ')"
log "installing the packages (about 300 MB)"
"$REDACTER_UV" pip sync --quiet --python "$REDACTER_PYTHON" --require-hashes --no-build \
  "$work/$REDACTER_REQUIREMENTS" 2>>"$work/uv.log" ||
  fail "uv couldn't install the packages: $(tail -n 3 "$work/uv.log" | tr '\n' ' ')"
"$REDACTER_UV" pip install --quiet --python "$REDACTER_PYTHON" --no-deps --no-build \
  "$work/$REDACTER_WHEEL" 2>>"$work/uv.log" ||
  fail "uv couldn't install redacter: $(tail -n 3 "$work/uv.log" | tr '\n' ' ')"
# The server must start, with its spaCy model, before it is called ready.
"$REDACTER_PYTHON" -c 'import redacter.mcp_server.server, en_core_web_sm' \
  2>>"$work/uv.log" ||
  fail "the installed redacter doesn't start: $(tail -n 3 "$work/uv.log" | tr '\n' ' ')"
# Only the app's windows need Qt, which needs the system's OpenGL and X or
# Wayland libraries: without them the server still runs, without its windows.
if ! "$REDACTER_PYTHON" -c 'import PySide6.QtWidgets' 2>>"$work/uv.log"; then
  log "the app's windows won't open (add_documents, restore_documents): Qt can't load: $(tail -n 1 "$work/uv.log")"
fi
touch "$REDACTER_READY"
log "Redacter $REDACTER_VERSION is ready"

# Other versions' environments: their plugin was updated. One that a server
# or guard still runs from stays until a later install; without pgrep, all
# stay.
if command -v pgrep >/dev/null 2>&1; then
  for old in "$envs"/*; do
    [ -d "$old" ] && [ ! -L "$old" ] && [ "$old" != "$REDACTER_ENV" ] || continue
    pgrep -f -- "$old/bin/python" >/dev/null 2>&1 && continue
    rm -rf "$old"
    rm -f "$old.failed"
  done
fi
exit 0
