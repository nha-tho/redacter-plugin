# The redacter plugin's folders, read by plugin/server.sh and
# plugin/hooks/guard.sh. They are fixed, not plugin options: Claude Desktop
# won't start a plugin server whose config uses plugin options, and Claude
# Code passes them to a server no other way (docs/claude-plugin.md).
#
# SOURCE: the private originals, which Claude never reads, in a folder for each
#   session, named after its id.
# ROOT: the redacted copies the server makes, in the same session folders. The
#   guard leaves open only the current session's, where Claude reads and changes
#   the copies with any tool.
# WORDS: the user's word lists (Excel, CSV or text), redacted in every copy
#   on top of what the detectors find. They hold the very values to hide, so
#   the guard keeps Claude out of this folder too.
# LOGS: the server's messages (server.log) and the guard's decisions
#   (guard.log). The server's name the original files, so the guard keeps
#   Claude out of this folder too; the user opens it.
# RESTORED: the documents the user restored in the Redacter app opened by
#   restore_documents, in the same session folders. They hold the real values again. The guard keeps
#   Claude out of it; the user opens it.
REDACTER_SOURCE="$HOME/Redacter/originals"
REDACTER_ROOT="$HOME/Redacter/redacted"
REDACTER_WORDS="$HOME/Redacter/words"
REDACTER_LOGS="$HOME/Redacter/logs"
REDACTER_RESTORED="$HOME/Redacter/restored"
