[CmdletBinding()]
param(
    [string]$GameDir
)

$ErrorActionPreference = 'Stop'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $scriptDir 'Find-RobRun.ps1')

$GameDir = Resolve-RobRunGameDir -GameDir $GameDir

$liveSdk = Join-Path $GameDir 'ROB RUN_Data\Plugins\x86_64\EOSSDK-Win64-Shipping.dll'
$serverDir = Join-Path $GameDir 'EACEmulator'
$serverExe = Join-Path $serverDir 'EACServer.exe'

# Patched V2 proxy: notification IDs made unique so the game's
# EosUtils.RemoveNotification no longer throws at the end of a match.
$proxyHash = '7E34C5E030C2A8C0946B9252BC3FD2CE3E6F1D841F3C4D23F2755C9BCB1C5E20'
$serverHash = 'D932948169B6CBC305C8224D8AB9C5FCBD26EE55F67F8D1E361D838249C43F7A'

if (-not (Test-Path -LiteralPath $liveSdk)) {
    throw "game EOS SDK not found: $liveSdk - run SETUPONCE.bat first"
}
if (-not (Test-Path -LiteralPath $serverExe)) {
    throw "server not found: $serverExe - run SETUPONCE.bat first"
}

# Stop the game before touching the plugin DLL: a running process holds the file
# open and the update copy would fail silently mid-install.
Get-Process -Name 'ROB RUN' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue

# Same for the server: it is copied from this package on every launch when the
# installed one is a different build, so a new EACServer.exe never needs a full
# reinstall. The file is locked while the process runs.
Get-Process -Name 'EACServer' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 300
$installedServerHash = (Get-FileHash -LiteralPath $serverExe -Algorithm SHA256).Hash
if ($installedServerHash -ne $serverHash) {
    Write-Host '==> the installed EACServer does not match this package - updating it'
    Copy-Item -LiteralPath (Join-Path $scriptDir 'EACServer.exe') -Destination $serverExe -Force
}

# Steam updates overwrite the plugin DLL and silently uninstall the emulator.
if ((Get-Item -LiteralPath $liveSdk).Length -gt 5MB) {
    throw 'the emulator proxy is not installed (the original EOS SDK is in the plugin folder) - run SETUPONCE.bat again'
}
$liveHash = (Get-FileHash -LiteralPath $liveSdk -Algorithm SHA256).Hash
if ($liveHash -ne $proxyHash) {
    Write-Host '==> the installed proxy does not match this package - reinstalling it'
    Copy-Item -LiteralPath (Join-Path $scriptDir 'EOSSDK-Win64-Shipping.dll') -Destination $liveSdk -Force
}

$serverRunning = Get-Process -Name 'EACServer' -ErrorAction SilentlyContinue
if (-not $serverRunning) {
    Write-Host '==> starting EACServer (minimized)'
    Start-Process -FilePath $serverExe -WorkingDirectory $serverDir -WindowStyle Minimized | Out-Null
} else {
    Write-Host '==> EACServer already running'
}

$deadline = (Get-Date).AddSeconds(20)
$ready = $false
while ((Get-Date) -lt $deadline) {
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $client.Connect('127.0.0.1', 7777)
        $ready = $client.Connected
    } catch {
        $ready = $false
    } finally {
        $client.Dispose()
    }
    if ($ready) { break }
    Start-Sleep -Milliseconds 250
}
if (-not $ready) {
    throw "server did not open port 7777 - see $(Join-Path $serverDir 'eac-emulator-server.log')"
}

Write-Host '==> launching ROB RUN.exe'
Start-Process -FilePath (Join-Path $GameDir 'ROB RUN.exe') -WorkingDirectory $GameDir | Out-Null
Write-Host 'game started.'

# Cleanly restart the game if the server drops it in a reconnect loop.
$watchdog = Join-Path $scriptDir 'Watchdog.ps1'
if (Test-Path -LiteralPath $watchdog) {
    $alreadyRunning = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -like '*Watchdog.ps1*' }
    if (-not $alreadyRunning) {
        $watchArgs = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$watchdog`" -GameDir `"$GameDir`""
        Start-Process -FilePath 'powershell.exe' -ArgumentList $watchArgs -WindowStyle Hidden | Out-Null
        Write-Host 'watchdog started.'
    }
}
