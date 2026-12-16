# The packaged Redacter the Windows plugin runs, read by plugin/server.ps1,
# plugin/install.ps1 and plugin/hooks/guard.ps1.
#
# The plugin is the project's source, but Windows has no bash, Python or uv to
# run it with. So it runs the release build of the same version instead: the
# Redacter folder (packaging/redacter.spec), with Python and every package in
# it: the server is `redacter-cli.exe --mcp-server` and the guard
# redacter-guard.exe. install.ps1 downloads it on the first start
# (Redacter-VERSION-windows-x64-plugin.zip: without the app's Redacter.exe,
# which the plugin never runs) from the release of the same version in nha-tho/redacter-plugin, the public
# repository the Windows plugin is installed from (scripts/publish-windows-plugin.sh).
# A build already unpacked there is used as it is, which is how a build made by
# hand is tried before its release.

# The plugin's version, which Release Please sets with the project's, so the
# build is always the one released with this plugin: pyproject.toml's in this
# repository, and the redacter-windows entry's in the public one, which has no
# pyproject.toml.
$PluginRoot = Split-Path -Parent $PSScriptRoot
$pyproject = Join-Path $PluginRoot 'pyproject.toml'
if (Test-Path -LiteralPath $pyproject) {
    $line = Select-String -LiteralPath $pyproject -Pattern '^version = "([^"]+)"' |
        Select-Object -First 1
    $RedacterVersion = $line.Matches[0].Groups[1].Value
} else {
    $marketplace = Get-Content -LiteralPath (Join-Path $PluginRoot '.claude-plugin\marketplace.json') -Raw |
        ConvertFrom-Json
    $RedacterVersion = ($marketplace.plugins | Where-Object { $_.name -eq 'redacter-windows' }).version
}

$RedacterBuilds = Join-Path $env:LOCALAPPDATA 'Redacter\plugin'
$RedacterBuild = Join-Path $RedacterBuilds "$RedacterVersion\Redacter"
$RedacterServer = Join-Path $RedacterBuild 'redacter-cli.exe'
# Only in builds made for the plugin, so it tells them from older ones.
$RedacterGuard = Join-Path $RedacterBuild 'redacter-guard.exe'
$RedacterArchive = "https://github.com/nha-tho/redacter-plugin/releases/download/v$RedacterVersion/Redacter-$RedacterVersion-windows-x64-plugin.zip"

# Quotes one argument so that a program that splits its command line the way
# CommandLineToArgvW does (Python, uv) gets it back unchanged. Backslashes are
# literal except before a quote, so the ones before a quote, and the ones at
# the end (before the closing quote), are doubled. An empty one becomes "".
function ConvertTo-CommandLineArgument([string]$arg) {
    if ($arg -ne '' -and $arg -notmatch '[\s"]') { return $arg }
    $arg = $arg -replace '(\\*)"', '$1$1\"'
    $arg = $arg -replace '(\\+)$', '$1$1'
    return '"' + $arg + '"'
}

function Join-CommandLine([string[]]$arguments) {
    return ($arguments | ForEach-Object { ConvertTo-CommandLineArgument $_ }) -join ' '
}
