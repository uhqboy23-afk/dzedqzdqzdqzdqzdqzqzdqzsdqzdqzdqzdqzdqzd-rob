[CmdletBinding()]
param(
    [string]$GameDir
)

$ErrorActionPreference = 'Stop'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $scriptDir 'Find-RobRun.ps1')

$GameDir = Resolve-RobRunGameDir -GameDir $GameDir

$pluginDir = Join-Path $GameDir 'ROB RUN_Data\Plugins\x86_64'
$liveSdk = Join-Path $pluginDir 'EOSSDK-Win64-Shipping.dll'
$backupSdk = Join-Path $pluginDir 'EOSSDK-Win64-Shipping.real.dll'
$serverDir = Join-Path $GameDir 'EACEmulator'

Write-Host '==> stopping the game and the server'
Get-Process -Name 'ROB RUN', 'EACServer' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 500

if (Test-Path -LiteralPath $backupSdk) {
    $backupSize = (Get-Item -LiteralPath $backupSdk).Length
    if ($backupSize -lt 5MB) {
        Write-Host '    the .real.dll backup is the proxy, not the original SDK'
        Write-Host '    verify the game files in Steam to get the original back'
        Remove-Item -LiteralPath $backupSdk -Force
    } else {
        Write-Host '==> restoring the original SDK'
        Copy-Item -LiteralPath $backupSdk -Destination $liveSdk -Force
        Remove-Item -LiteralPath $backupSdk -Force
    }
} else {
    Write-Host '    no .real.dll backup found - verify the game files in Steam if the proxy is still installed'
}

foreach ($name in @('config.json', 'steam_appid.txt')) {
    $path = Join-Path $GameDir $name
    if (Test-Path -LiteralPath $path) {
        Remove-Item -LiteralPath $path -Force
        Write-Host "    removed $name"
    }
}

Get-ChildItem -LiteralPath $GameDir -Filter 'eos-proxy*.log' -ErrorAction SilentlyContinue | ForEach-Object {
    Remove-Item -LiteralPath $_.FullName -Force
    Write-Host "    removed $($_.Name)"
}

if (Test-Path -LiteralPath $serverDir) {
    Remove-Item -LiteralPath $serverDir -Recurse -Force
    Write-Host '    removed EACEmulator'
}

Write-Host ''
Write-Host 'uninstalled.'
