# Download and unpack the Redacter build the Windows plugin runs (plugin/build.ps1),
# from the plugin's version's GitHub release. plugin/server.ps1 starts it in a
# process of its own on the first start, so the download goes on if the client
# stops waiting for the server; the next start then finds it.
#
# The download resumes where an earlier one stopped (curl.exe --continue-at),
# since one that is killed would otherwise start over at every start and never
# finish; its progress is logged every minute. It checks the archive against
# the SHA-256 published beside it in the release
# (Redacter-VERSION-windows-x64-plugin.zip.sha256), unpacks it beside its final place
# and renames it there, so a half-unpacked build is never run. Only one runs at
# a time (VERSION.lock, with its process id). Once the new build is in place,
# the ones of other versions are removed. Every step goes to LOGS\server.log.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'  # Windows PowerShell's bar slows downloads

. (Join-Path $PSScriptRoot 'folders.ps1')
. (Join-Path $PSScriptRoot 'build.ps1')

$log = Join-Path $RedacterLogs 'server.log'
function Write-Log([string]$message) {
    try {
        New-Item -ItemType Directory -Force -Path $RedacterLogs | Out-Null
        $line = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + " redacter-plugin: $message`r`n"
        [System.IO.File]::AppendAllText($log, $line)
    } catch { }
}

# Downloads $uri to $out, resuming a partial $out, and logs its size every minute.
function Get-Download([string]$uri, [string]$out) {
    $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
    if (-not (Test-Path -LiteralPath $curl)) {
        # Windows before 10 1803 has no curl.exe, and Invoke-WebRequest can't resume.
        Write-Log 'no curl.exe: downloading without resuming'
        Invoke-WebRequest -UseBasicParsing -Uri $uri -OutFile $out
        return
    }
    $start = New-Object System.Diagnostics.ProcessStartInfo
    $start.FileName = $curl
    $start.Arguments = Join-CommandLine @(
        '--fail', '--location', '--silent', '--show-error', '--retry', '3',
        '--continue-at', '-', '--output', $out, $uri
    )
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardError = $true
    $process = [System.Diagnostics.Process]::Start($start)
    $errors = $process.StandardError.ReadToEndAsync()
    while (-not $process.WaitForExit(60000)) {
        $size = 0
        if (Test-Path -LiteralPath $out) { $size = (Get-Item -LiteralPath $out).Length }
        Write-Log ('downloaded {0:N0} MB so far' -f ($size / 1MB))
    }
    $process.WaitForExit()
    if ($process.ExitCode -ne 0) {
        throw "curl.exe stopped with exit code $($process.ExitCode): $($errors.Result.Trim()); the next start resumes the download"
    }
}

if (Test-Path -LiteralPath $RedacterGuard) { exit 0 }
New-Item -ItemType Directory -Force -Path $RedacterBuilds | Out-Null

$lock = Join-Path $RedacterBuilds "$RedacterVersion.lock"
try {
    $held = [System.IO.File]::Open($lock, 'CreateNew', 'Write')
} catch {
    # Another one holds it, unless its process is gone.
    $other = (Get-Content -LiteralPath $lock -ErrorAction SilentlyContinue | Select-Object -First 1)
    if ($other -and (Get-Process -Id $other -ErrorAction SilentlyContinue)) { exit 0 }
    Remove-Item -LiteralPath $lock -Force -ErrorAction SilentlyContinue
    try { $held = [System.IO.File]::Open($lock, 'CreateNew', 'Write') } catch { exit 0 }
}
$bytes = [System.Text.Encoding]::ASCII.GetBytes("$PID")
$held.Write($bytes, 0, $bytes.Length)
$held.Flush()

$zip = Join-Path $RedacterBuilds "$RedacterVersion.zip.part"
$sum = Join-Path $RedacterBuilds "$RedacterVersion.zip.sha256"
$unpacking = Join-Path $RedacterBuilds "$RedacterVersion.unpacking"
$failed = $false
try {
    # Windows PowerShell 5.1 may offer only old TLS versions, which GitHub refuses.
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    if (Test-Path -LiteralPath $zip) {
        $had = (Get-Item -LiteralPath $zip).Length
        Write-Log ("first start: resuming the download of the Redacter $RedacterVersion build from {0:N0} MB, from $RedacterArchive" -f ($had / 1MB))
    } else {
        Write-Log "first start: downloading the Redacter $RedacterVersion build (about 140 MB) from $RedacterArchive"
    }
    Invoke-WebRequest -UseBasicParsing -Uri "$RedacterArchive.sha256" -OutFile $sum
    $expected = ((Get-Content -LiteralPath $sum -Raw).Trim() -split '\s+')[0].ToUpperInvariant()
    Write-Log "downloading the zip to $zip"
    Get-Download $RedacterArchive $zip
    Write-Log ('downloaded the zip ({0:N0} MB); checking its SHA-256' -f ((Get-Item -LiteralPath $zip).Length / 1MB))
    $actual = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($actual -ne $expected) {
        # A partial file that went wrong: start over next time rather than resume it.
        Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
        throw "the download doesn't match its SHA-256 (expected $expected, got $actual); it will be downloaded again at the next start"
    }
    Write-Log 'unpacking the build'
    if (Test-Path -LiteralPath $unpacking) { Remove-Item -LiteralPath $unpacking -Recurse -Force }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $unpacking)
    if (-not (Test-Path -LiteralPath (Join-Path $unpacking 'Redacter\redacter-guard.exe'))) {
        throw "the $RedacterVersion build has no redacter-guard.exe: it was released before the Windows plugin"
    }
    Move-Item -LiteralPath $unpacking -Destination (Join-Path $RedacterBuilds $RedacterVersion)
    Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
    Write-Log "the Redacter $RedacterVersion build is ready in $RedacterBuild"
    # Builds of other versions: their plugin was updated. One still running
    # can't be removed yet; the next update tries again.
    Get-ChildItem -LiteralPath $RedacterBuilds -Directory |
        Where-Object { $_.Name -ne $RedacterVersion } |
        Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    # Other versions' partial downloads.
    Get-ChildItem -LiteralPath $RedacterBuilds -File -Filter '*.zip.part' |
        Where-Object { $_.Name -ne "$RedacterVersion.zip.part" } |
        Remove-Item -Force -ErrorAction SilentlyContinue
} catch {
    $failed = $true
    Write-Log "couldn't get the Redacter build: $($_.Exception.Message)"
} finally {
    # The partial download stays, for the next start to resume.
    Remove-Item -LiteralPath $sum -Force -ErrorAction SilentlyContinue
    if ($failed -and (Test-Path -LiteralPath $unpacking)) {
        Remove-Item -LiteralPath $unpacking -Recurse -Force -ErrorAction SilentlyContinue
    }
    $held.Close()
    Remove-Item -LiteralPath $lock -Force -ErrorAction SilentlyContinue
}
if ($failed) { exit 1 }
exit 0
