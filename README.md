# Redacter for Claude on Windows

A Claude plugin that lets Claude read your documents with names, addresses and ID
numbers replaced by alias tokens, and keeps Claude's own file tools away from the
originals.

## Install

In Claude Code:

```
/plugin marketplace add nha-tho/redacter-plugin
/plugin install redacter-windows@redacter
```

In Claude Desktop, add the marketplace `nha-tho/redacter-plugin` on Cowork's plugins
page and install `redacter-windows`.

Nothing else needs to be installed. On its first start the plugin downloads the
Redacter app for Windows (about 140 MB) from this repository's
[releases](https://github.com/nha-tho/redacter-plugin/releases), checks it against
its published SHA-256, and runs from it, so the first start takes a few minutes.
If the server shows as failed, wait for the download to finish and start a new
session. Its progress is in `~/Redacter/logs/server.log`.

## Use

Put your documents in `~/Redacter/originals`. Claude reads only the redacted
copies, which the plugin keeps in `~/Redacter/redacted`: open them to see what
Claude sees.

The app isn't signed yet, so antivirus may hold it up the first time it runs.

This repository is published from the project's releases: changes made here are
overwritten by the next release.
