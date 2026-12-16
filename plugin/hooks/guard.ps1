# Run the redacter plugin's PreToolUse hook on Windows: the twin of guard.sh,
# for the redacter-windows plugin (.claude-plugin/marketplace.json). It runs
# redacter-guard.exe, guard.py as built into the Redacter build the plugin
# runs (plugin/build.ps1), on the plugin's folders (plugin/folders.ps1).
# guard.py writes each decision to LOGS\guard.log; a call this script denies
# itself is logged here.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File guard.ps1  < tool call (JSON)
#
# If the guard can't run (the build not downloaded yet, a crash) the call is
# denied: a hook that fails or times out lets the call through, so a guard
# that can't run must say no itself. The server's first start downloads the build.
$ErrorActionPreference = 'Stop'

function Deny([string]$why) {
    try {
        if ($RedacterLogs) {
            New-Item -ItemType Directory -Force -Path $RedacterLogs | Out-Null
            $line = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + " ? blocked: guard could not run ($why)`r`n"
            [System.IO.File]::AppendAllText((Join-Path $RedacterLogs 'guard.log'), $line)
        }
    } catch { }
    $reason = "Blocked by the redacter plugin: its guard could not run ($why). " +
        'Tell the user, who can wait for it or disable the redacter plugin.'
    $decision = @{ hookSpecificOutput = @{
        hookEventName = 'PreToolUse'
        permissionDecision = 'deny'
        permissionDecisionReason = $reason
    } }
    [Console]::Out.Write(($decision | ConvertTo-Json -Compress -Depth 3))
    exit 0
}

try {
    $plugin = Split-Path -Parent $PSScriptRoot
    . (Join-Path $plugin 'folders.ps1')
    . (Join-Path $plugin 'build.ps1')
} catch {
    Deny 'its files are missing'
}

if (-not (Test-Path -LiteralPath $RedacterGuard)) {
    Deny 'the Redacter build it runs is still being downloaded, on the server''s first start; server.log says when it is ready'
}

# Started through Process, as the server is, so the tool call on stdin
# reaches the guard byte for byte; only its answer on stdout is read.
$start = New-Object System.Diagnostics.ProcessStartInfo
$start.FileName = $RedacterGuard
$start.Arguments = Join-CommandLine @($RedacterSource, $RedacterRoot, $RedacterWords, $RedacterLogs, $RedacterRestored)
$start.UseShellExecute = $false
$start.RedirectStandardOutput = $true
$start.EnvironmentVariables['REDACTER_GUARD_LOG'] = Join-Path $RedacterLogs 'guard.log'
try {
    $process = [System.Diagnostics.Process]::Start($start)
    $out = $process.StandardOutput.ReadToEnd()
    $process.WaitForExit()
} catch {
    Deny "redacter-guard.exe didn't start: $($_.Exception.Message)"
}
if ($process.ExitCode -ne 0) { Deny "redacter-guard.exe failed (exit code $($process.ExitCode))" }
[Console]::Out.Write($out)
exit 0
