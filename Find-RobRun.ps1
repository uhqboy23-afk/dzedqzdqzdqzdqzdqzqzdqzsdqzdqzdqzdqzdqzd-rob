# Shared ROB RUN discovery. Dot-source this file; do not run it directly.

function Get-SteamLibraries {
    $libraries = New-Object System.Collections.Generic.List[string]

    $steamPath = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if (-not [string]::IsNullOrWhiteSpace($steamPath)) {
        $libraries.Add($steamPath)

        # Games are usually on a second drive: Steam keeps every library path in
        # libraryfolders.vdf next to the client, not in the registry.
        $libraryFile = Join-Path $steamPath 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $libraryFile) {
            foreach ($line in Get-Content -LiteralPath $libraryFile) {
                if ($line -match '"path"\s+"([^"]+)"') {
                    $libraries.Add($Matches[1].Replace('\\', '\'))
                }
            }
        }
    }

    foreach ($fallback in @('C:\Program Files (x86)\Steam', 'C:\Program Files\Steam')) {
        $libraries.Add($fallback)
    }

    return $libraries
}

function Find-RobRunInstall {
    foreach ($library in (Get-SteamLibraries)) {
        if ([string]::IsNullOrWhiteSpace($library)) { continue }
        $candidate = Join-Path $library 'steamapps\common\Rob Run'
        if (Test-Path -LiteralPath (Join-Path $candidate 'ROB RUN.exe')) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }
    return $null
}

# Returns only ROB RUN processes that are still alive. A process that is
# exiting can linger in the list with no executable path (zombie); it must not
# count as a running game, otherwise a second copy gets launched.
function Get-RobRunProcess {
    @(Get-Process -Name 'ROB RUN' -ErrorAction SilentlyContinue | Where-Object {
        $path = $null
        try { $path = $_.Path } catch { }
        -not [string]::IsNullOrWhiteSpace($path)
    })
}

function Resolve-RobRunGameDir {
    param([string]$GameDir)

    if ([string]::IsNullOrWhiteSpace($GameDir)) {
        $GameDir = Find-RobRunInstall
        if (-not $GameDir) {
            throw 'could not find ROB RUN through Steam - pass -GameDir "<steamapps>\common\Rob Run"'
        }
    }

    if (-not (Test-Path -LiteralPath (Join-Path $GameDir 'ROB RUN.exe'))) {
        throw "ROB RUN.exe not found in $GameDir"
    }
    return (Resolve-Path -LiteralPath $GameDir).Path
}
