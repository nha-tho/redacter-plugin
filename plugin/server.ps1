# Start the redacter plugin's MCP server on Windows, on its folders
# (plugin/folders.ps1): the twin of plugin/server.sh, for the redacter-windows
# plugin (.claude-plugin/marketplace.json). It runs the server from the
# Redacter build of the plugin's version (`redacter-cli.exe --mcp-server`,
# plugin/build.ps1), so Windows needs
# nothing installed first: on the first start, plugin/install.ps1 downloads it.
#
# SOURCE and the words folder are created if they are missing, so the server
# starts with nothing to serve rather than failing. Everything the server
# writes to stderr also goes to LOGS\server.log, each line with the time, since
# Claude Desktop keeps no log for a plugin's server; past 5 MB a new one
# starts, keeping the one before. stdout is the MCP channel: nothing here
# writes to it, and the server gets this script's own stdin and stdout.
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'folders.ps1')
. (Join-Path $PSScriptRoot 'build.ps1')

New-Item -ItemType Directory -Force -Path $RedacterSource, $RedacterWords | Out-Null
# The log is best effort: one that can't be written never stops the server.
$log = Join-Path $RedacterLogs 'server.log'
try { New-Item -ItemType Directory -Force -Path $RedacterLogs | Out-Null } catch { $log = $null }
$utf8 = New-Object System.Text.UTF8Encoding $false

function Write-Log([string]$line) {
    [Console]::Error.WriteLine($line)
    if (-not $log) { return }
    try {
        [System.IO.File]::AppendAllText($log, (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + " $line`r`n", $utf8)
    } catch { }
}

function Step-Log {
    if (-not $log) { return }
    try {
        if ((Test-Path -LiteralPath $log) -and (Get-Item -LiteralPath $log).Length -gt 5000000) {
            Move-Item -LiteralPath $log -Destination "$log.1" -Force
        }
    } catch { }
}

if (-not (Test-Path -LiteralPath $RedacterGuard)) {
    Write-Log "redacter-plugin: first start: getting the Redacter $RedacterVersion build (about 140 MB). This takes a few minutes; if Claude stops waiting, start a new session once server.log says it is ready."
    # A process of its own, so the download goes on if the client stops this one.
    $powershell = Join-Path $PSHOME 'powershell.exe'
    $installer = Start-Process -FilePath $powershell -WindowStyle Hidden -PassThru -ArgumentList (Join-CommandLine @(
        '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
        '-File', (Join-Path $PSScriptRoot 'install.ps1')
    ))
    while (-not (Test-Path -LiteralPath $RedacterGuard)) {
        if ($installer.HasExited -and -not (Test-Path -LiteralPath $RedacterGuard)) {
            # Maybe another session's download, still going: wait for it too.
            $lock = Join-Path $RedacterBuilds "$RedacterVersion.lock"
            if (-not (Test-Path -LiteralPath $lock)) {
                Write-Log "redacter-plugin: the Redacter build couldn't be installed: the reason is in $log"
                exit 1
            }
        }
        Start-Sleep -Seconds 2
    }
}

$start = New-Object System.Diagnostics.ProcessStartInfo
$start.FileName = $RedacterServer
$start.Arguments = Join-CommandLine @(
    '--mcp-server', $RedacterSource, $RedacterRoot, '--sessions',
    "--terms-dir=$RedacterWords", "--restored-dir=$RedacterRestored"
)
$start.UseShellExecute = $false
$start.RedirectStandardError = $true
# Python writes to a pipe in the ANSI code page.
$start.StandardErrorEncoding = [System.Text.Encoding]::GetEncoding(
    [System.Globalization.CultureInfo]::CurrentCulture.TextInfo.ANSICodePage)
$process = [System.Diagnostics.Process]::Start($start)
Step-Log
$n = 0
while ($null -ne ($line = $process.StandardError.ReadLine())) {
    Write-Log $line
    $n++
    if ($n % 100 -eq 0) { Step-Log }
}
$process.WaitForExit()
exit $process.ExitCode
