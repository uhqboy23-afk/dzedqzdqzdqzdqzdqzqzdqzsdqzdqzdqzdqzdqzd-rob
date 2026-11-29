[CmdletBinding()]
param(
    [string]$GameDir,
    [switch]$Launch
)

$ErrorActionPreference = 'Stop'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $scriptDir 'Find-RobRun.ps1')

$proxy = Join-Path $scriptDir 'EOSSDK-Win64-Shipping.dll'
$server = Join-Path $scriptDir 'EACServer.exe'
$appId = '4262460'
$pluginRelative = 'ROB RUN_Data\Plugins\x86_64'
$serverFolder = 'EACEmulator'

foreach ($file in @($proxy, $server)) {
    if (-not (Test-Path -LiteralPath $file)) { throw "missing package file: $file" }
}

$GameDir = Resolve-RobRunGameDir -GameDir $GameDir

$pluginDir = Join-Path $GameDir $pluginRelative
$liveSdk = Join-Path $pluginDir 'EOSSDK-Win64-Shipping.dll'
$backupSdk = Join-Path $pluginDir 'EOSSDK-Win64-Shipping.real.dll'
$clientConfig = Join-Path $GameDir 'config.json'
$steamAppIdFile = Join-Path $GameDir 'steam_appid.txt'
$serverDir = Join-Path $GameDir $serverFolder

if (-not (Test-Path -LiteralPath $liveSdk)) {
    throw "EOS SDK not found: $liveSdk"
}

Write-Host '==> stopping the game and the server'
Get-Process -Name 'ROB RUN', 'EACServer' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 500

# Shipped SDK ~19 MB, proxy ~1.1 MB. Size is the safe test across rebuilds.
function Test-IsProxy([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $false }
    return ((Get-Item -LiteralPath $path).Length -lt 5MB)
}

$backupExists = Test-Path -LiteralPath $backupSdk
if (Test-IsProxy $backupSdk) {
    throw @'
the .real.dll backup in the plugin folder is the proxy, not the original SDK.
Verify the game files in Steam first, then run this script again.
'@
}
if ((Test-IsProxy $liveSdk) -and -not $backupExists) {
    throw @'
the plugin folder already holds the proxy and there is no original SDK backup.
Verify the game files in Steam first, then run this script again.
'@
}

if (-not (Test-IsProxy $liveSdk)) {
    Copy-Item -LiteralPath $liveSdk -Destination $backupSdk -Force
    Write-Host "==> backed up original SDK -> $(Split-Path -Leaf $backupSdk)"
}

Write-Host '==> installing proxy'
Copy-Item -LiteralPath $proxy -Destination $liveSdk -Force

Write-Host "==> preparing $serverFolder"
New-Item -ItemType Directory -Path $serverDir -Force | Out-Null
Copy-Item -LiteralPath $server -Destination (Join-Path $serverDir 'EACServer.exe') -Force
Copy-Item -LiteralPath $backupSdk -Destination (Join-Path $serverDir 'EOSSDK-Win64-Shipping.dll') -Force

@'
{
    "tcp": 7777,
    "http": 7778,
    "logging": true
}
'@ | Set-Content -LiteralPath (Join-Path $serverDir 'config.json') -Encoding ASCII

@'
{
    "ip": "127.0.0.1",
    "ports": {
        "tcp": 7777,
        "http": 7778
    },
    "logger": true,
    "local_identity": true
}
'@ | Set-Content -LiteralPath $clientConfig -Encoding ASCII

Set-Content -LiteralPath $steamAppIdFile -Value $appId -Encoding ASCII

Write-Host ''
Write-Host 'installed:'
Write-Host "  proxy  : $liveSdk"
Write-Host "  backup : $backupSdk"
Write-Host "  server : $(Join-Path $serverDir 'EACServer.exe')"
Write-Host "  client : $clientConfig"
Write-Host "  appid  : $steamAppIdFile"

if ($Launch) {
    Write-Host ''
    Write-Host '==> starting EACServer'
    Start-Process -FilePath (Join-Path $serverDir 'EACServer.exe') -WorkingDirectory $serverDir | Out-Null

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
    Write-Host 'done - the game should reach its menu with an "EAC Emulator" console open.'
} else {
    Write-Host ''
    Write-Host 'next: double-click PLAY.bat, or start EACEmulator\EACServer.exe then ROB RUN.exe.'
}
