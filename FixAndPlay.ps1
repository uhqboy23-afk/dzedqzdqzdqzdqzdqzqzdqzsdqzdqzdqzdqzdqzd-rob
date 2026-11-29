[CmdletBinding()]
param(
    [string]$GameDir,
    [switch]$NoLaunch,
    [switch]$Verify
)

$ErrorActionPreference = 'Stop'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $scriptDir 'Find-RobRun.ps1')

$proxyHash  = '7E34C5E030C2A8C0946B9252BC3FD2CE3E6F1D841F3C4D23F2755C9BCB1C5E20'
$serverHash = 'D932948169B6CBC305C8224D8AB9C5FCBD26EE55F67F8D1E361D838249C43F7A'
$appId = '4262460'

function Write-Step([string]$text) { Write-Host "==> $text" }
function Write-Warn([string]$text) { Write-Host "    $text" -ForegroundColor Yellow }
function Write-Ok([string]$text)   { Write-Host "    $text" -ForegroundColor Green }

$GameDir = Resolve-RobRunGameDir -GameDir $GameDir
$pluginDir   = Join-Path $GameDir 'ROB RUN_Data\Plugins\x86_64'
$liveSdk     = Join-Path $pluginDir 'EOSSDK-Win64-Shipping.dll'
$backupSdk   = Join-Path $pluginDir 'EOSSDK-Win64-Shipping.real.dll'
$serverDir   = Join-Path $GameDir 'EACEmulator'
$serverExe   = Join-Path $serverDir 'EACServer.exe'
$serverLog   = Join-Path $serverDir 'eac-emulator-server.log'
$clientCfg   = Join-Path $GameDir 'config.json'
$appIdFile   = Join-Path $GameDir 'steam_appid.txt'

if ($Verify) {
    Write-Step 'asking Steam to verify the game files'
    Start-Process "steam://validate/$appId"
    Write-Ok 'Steam is checking the install. Wait for it to finish, then run FIX-AND-PLAY.bat again.'
    exit 0
}

Write-Step "game folder: $GameDir"

Write-Step 'removing the mark-of-the-web from the package (SmartScreen block)'
Get-ChildItem -LiteralPath $scriptDir -File | Unblock-File -ErrorAction SilentlyContinue

Write-Step 'stopping the game and the server'
Get-Process -Name 'ROB RUN', 'EACServer' -ErrorAction SilentlyContinue |
    Stop-Process -Force -ErrorAction SilentlyContinue

# Wait until the old game is really gone: starting a new copy while the first
# one is still closing gives two windows and a login conflict.
$stopDeadline = (Get-Date).AddSeconds(10)
while ((Get-Date) -lt $stopDeadline -and (Get-RobRunProcess).Count -gt 0) {
    Start-Sleep -Milliseconds 250
}
if ((Get-RobRunProcess).Count -gt 0) {
    & taskkill.exe /F /T /IM 'ROB RUN.exe' 2>$null | Out-Null
    Start-Sleep -Seconds 1
}

# A leftover watchdog would keep the single-instance mutex and block the new one.
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -like '*Watchdog.ps1*' -and $_.ProcessId -ne $PID } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }

Start-Sleep -Milliseconds 600

function Test-IsProxy([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $false }
    return ((Get-Item -LiteralPath $path).Length -lt 5MB)
}

function Get-Sha([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return '' }
    return (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
}

if (-not (Test-Path -LiteralPath $liveSdk)) {
    throw "EOS SDK missing: $liveSdk - run VERIFY-AND-REPAIR.bat first"
}

$liveIsProxy = Test-IsProxy $liveSdk
$backupOk = (Test-Path -LiteralPath $backupSdk) -and -not (Test-IsProxy $backupSdk)

if ($liveIsProxy -and -not $backupOk) {
    throw 'the proxy is installed but the original SDK backup is missing or wrong. Run VERIFY-AND-REPAIR.bat, then this script again.'
}

if (-not $liveIsProxy) {
    Write-Step 'original SDK is in place - backing it up'
    Copy-Item -LiteralPath $liveSdk -Destination $backupSdk -Force
    $backupOk = $true
}

if ((Get-Sha $liveSdk) -ne $proxyHash) {
    Write-Step 'installing / refreshing the EOS proxy'
    Copy-Item -LiteralPath (Join-Path $scriptDir 'EOSSDK-Win64-Shipping.dll') -Destination $liveSdk -Force
    Write-Ok 'proxy written'
} else {
    Write-Ok 'proxy hash OK'
}

New-Item -ItemType Directory -Path $serverDir -Force | Out-Null

if ((Get-Sha $serverExe) -ne $serverHash) {
    Write-Step 'installing / refreshing EACServer'
    Copy-Item -LiteralPath (Join-Path $scriptDir 'EACServer.exe') -Destination $serverExe -Force
    Write-Ok 'server written'
} else {
    Write-Ok 'server hash OK'
}

$realSdkForServer = Join-Path $serverDir 'EOSSDK-Win64-Shipping.dll'
if (-not (Test-Path -LiteralPath $realSdkForServer) -or (Test-IsProxy $realSdkForServer)) {
    Write-Step 'restoring the real SDK next to the server'
    Copy-Item -LiteralPath $backupSdk -Destination $realSdkForServer -Force
}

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
'@ | Set-Content -LiteralPath $clientCfg -Encoding ASCII

Set-Content -LiteralPath $appIdFile -Value $appId -Encoding ASCII

Write-Step 'checking port 7777'
$owner = Get-NetTCPConnection -LocalPort 7777 -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
if ($owner) {
    $proc = Get-Process -Id $owner.OwningProcess -ErrorAction SilentlyContinue
    if ($proc -and $proc.ProcessName -eq 'EACServer') {
        Write-Warn 'a leftover EACServer holds the port - killing it'
        Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 500
    } else {
        throw "port 7777 is taken by $($proc.ProcessName) (pid $($owner.OwningProcess)). Close it and retry."
    }
}

Write-Step 'starting EACServer'
Start-Process -FilePath $serverExe -WorkingDirectory $serverDir -WindowStyle Minimized | Out-Null

$deadline = (Get-Date).AddSeconds(25)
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
    if (Test-Path -LiteralPath $serverLog) {
        Write-Host ''
        Write-Host '--- last lines of the server log ---'
        Get-Content -LiteralPath $serverLog -Tail 25
        Write-Host '------------------------------------'
    }
    throw 'EACServer did not open port 7777. Read the log above.'
}
Write-Ok 'server up on 127.0.0.1:7777'

if ($NoLaunch) {
    Write-Ok 'server left running (-NoLaunch)'
    exit 0
}

Write-Step 'launching ROB RUN.exe'
if ((Get-RobRunProcess).Count -gt 0) {
    throw 'a ROB RUN instance is still running - close it and retry'
}
$launchTime = Get-Date
Start-Process -FilePath (Join-Path $GameDir 'ROB RUN.exe') -WorkingDirectory $GameDir | Out-Null
Write-Ok 'game started - keep the EACServer window open'

# Show which region the game actually reached, so "EU" is verified, not assumed.
$playerLog = Join-Path $env:USERPROFILE 'AppData\LocalLow\Kefir\ROB RUN\Player.log'
$regionDeadline = (Get-Date).AddSeconds(45)
$regionShown = $false
while (-not $regionShown -and (Get-Date) -lt $regionDeadline) {
    if (Test-Path -LiteralPath $playerLog) {
        $item = Get-Item -LiteralPath $playerLog -ErrorAction SilentlyContinue
        if ($item -and $item.LastWriteTime -gt $launchTime) {
            $hit = Select-String -LiteralPath $playerLog -Pattern 'GetAddress completed id=region_user host=(\S+)' -ErrorAction SilentlyContinue |
                Select-Object -Last 1
            if ($hit) {
                $hostName = $hit.Matches[0].Groups[1].Value
                $region = if ($hostName -match 'prod-game-eu') { 'EU' }
                          elseif ($hostName -match 'prod-game-us') { 'US' }
                          else { 'inconnue' }
                $pingHit = Select-String -LiteralPath $playerLog -Pattern 'GetPing completed id=region_user .*ping=(\d+)' -ErrorAction SilentlyContinue |
                    Select-Object -Last 1
                $ping = if ($pingHit) { $pingHit.Matches[0].Groups[1].Value } else { '?' }
                Write-Ok "serveur $region confirme - ping $ping ms"
                $regionShown = $true
            }
        }
    }
    if (-not $regionShown) { Start-Sleep -Milliseconds 500 }
}
if (-not $regionShown) {
    Write-Warn 'region pas encore affichee (le jeu charge encore) - le watchdog la notera'
}

Write-Step 'starting the anti-loop watchdog'
$watchdog = Join-Path $scriptDir 'Watchdog.ps1'
if (Test-Path -LiteralPath $watchdog) {
    $alreadyRunning = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -like '*Watchdog.ps1*' }
    if (-not $alreadyRunning) {
        $watchArgs = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$watchdog`" -GameDir `"$GameDir`""
        Start-Process -FilePath 'powershell.exe' -ArgumentList $watchArgs -WindowStyle Hidden | Out-Null
        Write-Ok 'watchdog actif (redemarrage propre si boucle deconnexion)'
    } else {
        Write-Ok 'watchdog deja actif'
    }
}

Write-Host ''
Write-Host 'EU est deja la region de ce compte (le jeu se connecte aux hotes'
Write-Host 'prod-game-eu-*). Si le jeu te deconnecte en boucle, le watchdog'
Write-Host 'redemarre proprement le jeu et le serveur tout seul.'
Write-Host 'Journal du watchdog : watchdog.log'
Write-Host ''
Write-Host 'If the game kicks you with E-0503, the emulator is detected for that'
Write-Host 'session. Close everything, wait a few minutes, run this script again.'
