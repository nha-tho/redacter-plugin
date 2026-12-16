# The redacter plugin's folders on Windows, read by plugin/server.ps1 and
# plugin/hooks/guard.ps1: the twin of folders.sh, which says what each is for.
# They must stay the same folders (tests/test_plugin_guard.py checks).
$RedacterSource = Join-Path $HOME 'Redacter\originals'
$RedacterRoot = Join-Path $HOME 'Redacter\redacted'
$RedacterWords = Join-Path $HOME 'Redacter\words'
$RedacterLogs = Join-Path $HOME 'Redacter\logs'
$RedacterRestored = Join-Path $HOME 'Redacter\restored'
