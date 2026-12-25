# Redacter for Claude

A Claude plugin that lets Claude read your documents with names, addresses and ID
numbers replaced by alias tokens, and keeps Claude's own file tools away from the
originals.

## Install

In Claude Code:

```
/plugin marketplace add nha-tho/redacter-plugin
/plugin install redacter@redacter            # macOS, Linux
/plugin install redacter-windows@redacter    # Windows
```

In Claude Desktop, add the marketplace `nha-tho/redacter-plugin` on Cowork's plugins
page and install `redacter` (macOS, Linux) or `redacter-windows` (Windows).

Nothing else needs to be installed. On its first start the plugin gets Redacter from
this repository's [releases](https://github.com/nha-tho/redacter-plugin/releases)
and checks every download against its published SHA-256:

- **Windows:** the Redacter app (about 140 MB), which it runs from.
- **macOS and Linux:** [uv](https://docs.astral.sh/uv/), then Python and the
  Redacter package with its pinned dependencies (about 300 MB to download, 840 MB on
  disk), in a folder of its own. It needs macOS 14 or later on Apple Silicon (not
  an Intel Mac), or Linux on x86_64 (Ubuntu 22.04, Debian 12 or later) or ARM64
  (Ubuntu 24.04 or later).

The first start takes a few minutes. If the server shows as failed, wait for it to
finish and start a new session. Its progress is in `~/Redacter/logs/server.log`.

## Use

Claude adds documents through the Redacter app: ask it about one, and the app opens for
you to pick the file. Each Claude session has its own documents: the originals go in
`~/Redacter/originals/SESSION-ID`, and Claude works only on the redacted copies in
`~/Redacter/redacted/SESSION-ID`. It can read and edit them and add files there, and its
changes are kept when you resume the session. Open them to see what Claude sees. A new or
forked session starts empty, and files put directly in `~/Redacter/originals` are not used.
To clean up after a session, delete its folders.

The app isn't signed yet, so antivirus may hold it up the first time it runs.

This repository is published from the project's releases: changes made here are
overwritten by the next release.
