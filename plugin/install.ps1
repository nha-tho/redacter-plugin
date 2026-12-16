# Download and unpack the Redacter build the Windows plugin runs (plugin/build.ps1),
# from the plugin's version's GitHub release. plugin/server.ps1 starts it in a
# process of its own on the first start, so the download goes on if the client
# stops waiting for the server; the next start then finds it.
#
# It checks the archive against the SHA-256 published beside it in the release
# (Redacter-VERSION-windows-x64.zip.sha256), unpacks it beside its final place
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
    Write-Log "first start: downloading the Redacter $RedacterVersion build (about 400 MB) from $RedacterArchive"
    Invoke-WebRequest -UseBasicParsing -Uri "$RedacterArchive.sha256" -OutFile $sum
    $expected = ((Get-Content -LiteralPath $sum -Raw).Trim() -split '\s+')[0].ToUpperInvariant()
    Invoke-WebRequest -UseBasicParsing -Uri $RedacterArchive -OutFile $zip
    $actual = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($actual -ne $expected) {
        throw "the download doesn't match its SHA-256 (expected $expected, got $actual); it will be tried again at the next start"
    }
    Write-Log 'unpacking the build'
    if (Test-Path -LiteralPath $unpacking) { Remove-Item -LiteralPath $unpacking -Recurse -Force }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $unpacking)
    if (-not (Test-Path -LiteralPath (Join-Path $unpacking 'Redacter\redacter-guard.exe'))) {
        throw "the $RedacterVersion build has no redacter-guard.exe: it was released before the Windows plugin"
    }
    Move-Item -LiteralPath $unpacking -Destination (Join-Path $RedacterBuilds $RedacterVersion)
    Write-Log "the Redacter $RedacterVersion build is ready in $RedacterBuild"
    # Builds of other versions: their plugin was updated. One still running
    # can't be removed yet; the next update tries again.
    Get-ChildItem -LiteralPath $RedacterBuilds -Directory |
        Where-Object { $_.Name -ne $RedacterVersion } |
        Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
} catch {
    $failed = $true
    Write-Log "couldn't get the Redacter build: $($_.Exception.Message)"
} finally {
    Remove-Item -LiteralPath $zip, $sum -Force -ErrorAction SilentlyContinue
    if ($failed -and (Test-Path -LiteralPath $unpacking)) {
        Remove-Item -LiteralPath $unpacking -Recurse -Force -ErrorAction SilentlyContinue
    }
    $held.Close()
    Remove-Item -LiteralPath $lock -Force -ErrorAction SilentlyContinue
}
if ($failed) { exit 1 }
exit 0
