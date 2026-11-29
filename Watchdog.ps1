[CmdletBinding()]
param(
    [string]$GameDir,
    [int]$MaxRestarts = 3
)

$ErrorActionPreference = 'Stop'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $scriptDir 'Find-RobRun.ps1')

$GameDir   = Resolve-RobRunGameDir -GameDir $GameDir
$serverDir = Join-Path $GameDir 'EACEmulator'
$serverExe = Join-Path $serverDir 'EACServer.exe'
$gameExe   = Join-Path $GameDir 'ROB RUN.exe'
$playerLog = Join-Path $env:USERPROFILE 'AppData\LocalLow\Kefir\ROB RUN\Player.log'
$proxyLog  = Join-Path $GameDir 'eos-proxy.log'
$watchLog  = Join-Path $scriptDir 'watchdog.log'

# One watchdog per machine: a second copy exits immediately.
$mutex = New-Object System.Threading.Mutex($false, 'Global\RobRunEacWatchdog')
$ownsMutex = $false
try {
    $ownsMutex = $mutex.WaitOne(0)
} catch [System.Threading.AbandonedMutexException] {
    # The previous watchdog was killed (game restart); we inherit the mutex.
    $ownsMutex = $true
}
if (-not $ownsMutex) { exit 0 }

function Write-Log([string]$message) {
    $line = '[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $message
    Add-Content -LiteralPath $watchLog -Value $line -Encoding UTF8
}

function Start-Server {
    Get-Process -Name 'EACServer' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 600
    Start-Process -FilePath $serverExe -WorkingDirectory $serverDir -WindowStyle Minimized | Out-Null

    $deadline = (Get-Date).AddSeconds(20)
    while ((Get-Date) -lt $deadline) {
        $client = New-Object System.Net.Sockets.TcpClient
        try {
            $client.Connect('127.0.0.1', 7777)
            if ($client.Connected) { return $true }
        } catch {
        } finally {
            $client.Dispose()
        }
        Start-Sleep -Milliseconds 300
    }
    return $false
}

function Test-GameShutdown {
    # The proxy logs EOS_Platform_Release + EOS_Shutdown when the player quits
    # normally. EACServer exits at the same time, but the watchdog must not
    # relaunch the game behind the player's back.
    if (-not (Test-Path -LiteralPath $proxyLog)) { return $false }
    try {
        $tail = @(Get-Content -LiteralPath $proxyLog -Tail 15 -ErrorAction Stop)
    } catch {
        return $false
    }
    $lastBuild = -1
    $lastShutdown = -1
    for ($i = 0; $i -lt $tail.Count; $i++) {
        if ($tail[$i] -match 'EOS proxy build') { $lastBuild = $i }
        if ($tail[$i] -match 'EOS_Platform_Release|EOS_Shutdown') { $lastShutdown = $i }
    }
    if ($lastShutdown -lt 0) { return $false }

    # A build line after the shutdown means a new game session already started;
    # that shutdown belongs to the previous session and must be ignored.
    if ($lastBuild -gt $lastShutdown) { return $false }

    if ($tail[$lastShutdown] -match '^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})') {
        $stamp = [datetime]::MinValue
        if ([datetime]::TryParseExact($Matches[1], 'yyyy-MM-dd HH:mm:ss', $null, 'None', [ref]$stamp)) {
            return ((Get-Date) - $stamp).TotalSeconds -lt 60
        }
    }
    return $true
}

function Restart-Emu([string]$reason) {
    Write-Log "restart ($reason)"
    Get-Process -Name 'ROB RUN', 'EACServer' -ErrorAction SilentlyContinue |
        Stop-Process -Force -ErrorAction SilentlyContinue

    # Wait until the old game is really gone. Launching a second copy while the
    # first one is still closing creates two game windows and a login conflict.
    $deadline = (Get-Date).AddSeconds(10)
    while ((Get-Date) -lt $deadline -and (Get-RobRunProcess).Count -gt 0) {
        Start-Sleep -Milliseconds 250
    }
    if ((Get-RobRunProcess).Count -gt 0) {
        & taskkill.exe /F /T /IM 'ROB RUN.exe' 2>$null | Out-Null
        Start-Sleep -Seconds 1
    }
    if ((Get-RobRunProcess).Count -gt 0) {
        Write-Log 'old game did not exit, restart cancelled'
        return $false
    }

    if (-not (Start-Server)) {
        Write-Log 'EACServer did not come back on port 7777'
        return $false
    }
    Start-Sleep -Milliseconds 800
    if ((Get-RobRunProcess).Count -gt 0) {
        Write-Log 'a game instance appeared during the restart, launch cancelled'
        return $false
    }
    Start-Process -FilePath $gameExe -WorkingDirectory $GameDir | Out-Null
    return $true
}

Write-Log 'watchdog started'

$events = New-Object System.Collections.Generic.List[object]
$bytePos = 0
$pending = ''
$currentStamp = $null
$sawGame = $false
$restarts = 0
$lastRestart = [datetime]::MinValue
$lastRegion = ''
$started = Get-Date

# Skip what was already written before the watchdog started.
if (Test-Path -LiteralPath $playerLog) {
    $bytePos = (Get-Item -LiteralPath $playerLog).Length
}

while ($true) {
    $game = @(Get-RobRunProcess)
    $server = Get-Process -Name 'EACServer' -ErrorAction SilentlyContinue

    if (-not $game) {
        if (-not $sawGame) {
            if (((Get-Date) - $started).TotalSeconds -gt 90) {
                Write-Log 'game never appeared, watchdog stops'
                break
            }
        } else {
            Write-Log 'game closed, watchdog stops'
            Get-Process -Name 'EACServer' -ErrorAction SilentlyContinue |
                Stop-Process -Force -ErrorAction SilentlyContinue
            break
        }
    } else {
        $sawGame = $true
    }

    # The local server must stay alive: without it the proxy cannot work.
    if ($sawGame -and -not $server) {
        # EACServer also exits when the player closes the game. Give the game a
        # few seconds to finish closing before deciding the server crashed.
        $stopping = $false
        $grace = (Get-Date).AddSeconds(6)
        while ((Get-Date) -lt $grace) {
            if (Test-GameShutdown) { $stopping = $true; break }
            if ((Get-RobRunProcess).Count -eq 0) { $stopping = $true; break }
            Start-Sleep -Milliseconds 500
        }
        if ($stopping) {
            Write-Log 'game is shutting down, watchdog stops'
            Get-Process -Name 'EACServer' -ErrorAction SilentlyContinue |
                Stop-Process -Force -ErrorAction SilentlyContinue
            break
        }
        if (((Get-Date) - $lastRestart).TotalSeconds -gt 30) {
            $restarts++
            $lastRestart = Get-Date
            if ($restarts -gt $MaxRestarts) {
                Write-Log 'too many restarts, watchdog stops'
                break
            }
            if (-not (Restart-Emu 'EACServer died')) { break }
            $events.Clear()
            $bytePos = 0
            $pending = ''
        }
    }

    if (Test-Path -LiteralPath $playerLog) {
        $newLines = @()
        try {
            $stream = [IO.File]::Open($playerLog, 'Open', 'Read', 'ReadWrite')
            try {
                if ($stream.Length -lt $bytePos) {
                    # New session: the game truncated Player.log.
                    $bytePos = 0
                    $pending = ''
                    $events.Clear()
                    $currentStamp = $null
                }
                if ($stream.Length -gt $bytePos) {
                    $stream.Position = $bytePos
                    $count = [int]($stream.Length - $bytePos)
                    $buffer = New-Object byte[] $count
                    $read = $stream.Read($buffer, 0, $count)
                    $bytePos += $read
                    $text = $pending + [Text.Encoding]::UTF8.GetString($buffer, 0, $read)
                    $parts = $text -split "`n"
                    if ($parts.Count -le 1) {
                        $pending = $text
                    } else {
                        $pending = $parts[$parts.Count - 1]
                        $newLines = $parts[0..($parts.Count - 2)]
                    }
                }
            } finally {
                $stream.Dispose()
            }
        } catch {
            # File busy: retry on the next tick.
        }

        foreach ($line in $newLines) {
            if ($line -match '^\[(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{3})\]') {
                $currentStamp = $Matches[1]
            }

            if ($line -match 'host=(prod-game-[a-z0-9\-\.]+)') {
                $hostName = $Matches[1]
                if ($hostName -ne $lastRegion) {
                    $lastRegion = $hostName
                    $region = if ($hostName -match 'prod-game-eu') { 'EU' }
                              elseif ($hostName -match 'prod-game-us') { 'US' }
                              else { 'unknown' }
                    Write-Log "region $region ($hostName)"
                }
            }

            if ($line -match 'GetPing completed id=region_user .*ping=(\d+)') {
                Write-Log "region ping $($Matches[1]) ms"
            }

            if ($line -match 'DisconnectedNetworkPeerPacket battle') {
                $events.Add([pscustomobject]@{ Kind = 'battle_dc'; Time = $currentStamp })
            }
            if ($line -match 'NetworkStep - Changed on "InBattle"') {
                $events.Add([pscustomobject]@{ Kind = 'battle_enter'; Time = $currentStamp })
            }
        }
    }

    $cutoff = (Get-Date).AddMinutes(-3)
    $recent = @($events | Where-Object {
        $parsed = [datetime]::MinValue
        if ([datetime]::TryParse($_.Time, [ref]$parsed)) { $parsed -gt $cutoff } else { $false }
    })

    $drops = @($recent | Where-Object { $_.Kind -eq 'battle_dc' }).Count
    $enters = @($recent | Where-Object { $_.Kind -eq 'battle_enter' }).Count

    $cooledDown = ((Get-Date) - $lastRestart).TotalSeconds -gt 90
    if ($cooledDown -and ($drops -ge 3 -or $enters -ge 6)) {
        $restarts++
        $lastRestart = Get-Date
        Write-Log "loop detected (drops=$drops enters=$enters in 3 min)"
        if ($restarts -gt $MaxRestarts) {
            Write-Log 'too many restarts, watchdog stops'
            break
        }
        if (-not (Restart-Emu 'reconnect loop')) { break }
        $events.Clear()
        $bytePos = 0
        $pending = ''
    }

    Start-Sleep -Seconds 2
}

$mutex.ReleaseMutex()
$mutex.Dispose()
