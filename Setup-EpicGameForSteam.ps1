<#
.SYNOPSIS
    Sets up an installed Epic Games Store title to launch cleanly through Steam
    (as a non-Steam game) via OSOL (OriginSteamOverlayLauncher), including Steam
    Input / overlay support, without the entitlement/anti-cheat failures that come
    from launching the game's exe directly.

.DESCRIPTION
    This is an interactive, one-time SETUP wizard -- run it once per game, not as
    the actual launcher. It will:
      1. Read Epic Games Launcher's local manifests to list your installed titles.
      2. Build the game's "com.epicgames.launcher://" launch URI automatically.
      3. Launch the game once and watch running processes to figure out which one
         is the REAL long-running game process, as opposed to a short-lived
         bootstrap/stub executable (very common with Unreal Engine + anti-cheat
         titles -- the stub can exit in seconds while the real game keeps running
         under a completely different process name).
      4. Download the latest OSOL release and write out a working .ini for it.
      5. Tell you exactly what to add to Steam as a non-Steam game.

    Run this in a normal PowerShell window (not hidden/via Steam) so you can see
    the prompts.
#>

$ErrorActionPreference = "Stop"

function Write-Step($msg) { Write-Host "`n=== $msg ===" -ForegroundColor Cyan }
function Write-Info($msg) { Write-Host $msg -ForegroundColor Gray }
function Write-Ok($msg) { Write-Host $msg -ForegroundColor Green }
function Write-Warn($msg) { Write-Host $msg -ForegroundColor Yellow }

function Show-Banner {
    param([string[]]$Lines, [string]$Color = "Cyan")
    $width = (($Lines | Measure-Object -Property Length -Maximum).Maximum) + 4
    $top = "$([char]0x2554)" + ("$([char]0x2550)" * ($width - 2)) + "$([char]0x2557)"
    $bottom = "$([char]0x255A)" + ("$([char]0x2550)" * ($width - 2)) + "$([char]0x255D)"
    Write-Host ""
    Write-Host $top -ForegroundColor $Color
    foreach ($line in $Lines) {
        $pad = $width - 2 - $line.Length
        $left = [Math]::Floor($pad / 2)
        $right = $pad - $left
        Write-Host ("$([char]0x2551)" + (" " * $left) + $line + (" " * $right) + "$([char]0x2551)") -ForegroundColor $Color
    }
    Write-Host $bottom -ForegroundColor $Color
    Write-Host ""
}

# ---------------------------------------------------------------------------
# 1. Find installed Epic games from local manifests
# ---------------------------------------------------------------------------
function Get-InstalledEpicGames {
    $manifestDir = "C:\ProgramData\Epic\EpicGamesLauncher\Data\Manifests"
    if (-not (Test-Path $manifestDir)) {
        throw "Epic manifest folder not found at '$manifestDir'. Is Epic Games Launcher installed?"
    }
    $games = @()
    Get-ChildItem -Path $manifestDir -Filter "*.item" -ErrorAction SilentlyContinue | ForEach-Object {
        try {
            $data = Get-Content $_.FullName -Raw | ConvertFrom-Json
            if ($data.DisplayName -and $data.CatalogNamespace -and $data.CatalogItemId -and $data.AppName) {
                $games += [PSCustomObject]@{
                    DisplayName      = $data.DisplayName
                    CatalogNamespace = $data.CatalogNamespace
                    CatalogItemId    = $data.CatalogItemId
                    AppName          = $data.AppName
                    InstallLocation  = $data.InstallLocation
                    LaunchExecutable = $data.LaunchExecutable
                }
            }
        } catch {
            Write-Warn "Could not parse manifest: $($_.Name)"
        }
    }
    return $games
}

# ---------------------------------------------------------------------------
# 2. Build the Epic launcher URI for a given game
# ---------------------------------------------------------------------------
function New-EpicLauncherUri($game) {
    return "com.epicgames.launcher://apps/$($game.CatalogNamespace)%3A$($game.CatalogItemId)%3A$($game.AppName)?action=launch"
}

# ---------------------------------------------------------------------------
# 3. Find EpicGamesLauncher.exe
# ---------------------------------------------------------------------------
function Find-EpicGamesLauncherExe {
    $candidates = @(
        "C:\Program Files\Epic Games\Launcher\Engine\Binaries\Win64\EpicGamesLauncher.exe",
        "C:\Program Files (x86)\Epic Games\Launcher\Engine\Binaries\Win64\EpicGamesLauncher.exe"
    )
    foreach ($c in $candidates) {
        if (Test-Path $c) { return $c }
    }
    return $null
}

# ---------------------------------------------------------------------------
# 4. Watch running processes while the game launches, to find the real
#    long-running process (as opposed to a short-lived bootstrap stub)
# ---------------------------------------------------------------------------
function Watch-ForRealGameProcess($installLocation) {
    Write-Step "Detecting the real game process"
    Write-Info "About to take a snapshot of currently running processes, then launch the"
    Write-Info "game. Once it's finished loading and you're at the title/main menu, come"
    Write-Info "back here and press Enter -- don't close the game yet."
    Write-Host ""
    Read-Host "Press Enter to take the baseline snapshot"

    $baseline = Get-Process | Select-Object -ExpandProperty Id
    $seen = @{}  # name -> first seen time
    $stillRunningAtEnd = @{}

    Write-Ok "Baseline captured ($($baseline.Count) processes). Launching the game now via the URI..."
    Start-Process $script:launchUri
    Write-Info "Now monitoring new processes for up to 3 minutes. Play until you reach the"
    Write-Info "main menu / a loading screen, THEN come back and press Enter to stop watching."
    Write-Host ""

    $deadline = (Get-Date).AddMinutes(3)
    $stopRequested = $false
    $canCheckKeys = $true
    try { [Console]::KeyAvailable | Out-Null } catch { $canCheckKeys = $false }
    if (-not $canCheckKeys) {
        Write-Warn "Console input isn't interactive here -- will just watch for the full 3 minutes."
    }

    while ((Get-Date) -lt $deadline -and -not $stopRequested) {
        $current = Get-Process
        foreach ($p in $current) {
            if ($baseline -notcontains $p.Id) {
                $key = $p.ProcessName
                if (-not $seen.ContainsKey($key)) {
                    $seen[$key] = @{ FirstSeen = Get-Date; Paths = @() }
                }
                try {
                    $path = $p.Path
                    if ($path -and $installLocation -and $path -like "$installLocation*") {
                        $seen[$key].Paths = @($path)
                    }
                } catch {}
            }
        }

        # non-blocking check for a keypress so we can poll processes AND watch for
        # the user's "stop watching" signal in the same loop, without background jobs
        # (jobs run in a separate process and can't see this console's input)
        if ($canCheckKeys) {
            $waited = 0
            while ($waited -lt 2000) {
                if ([Console]::KeyAvailable) {
                    [Console]::ReadKey($true) | Out-Null
                    $stopRequested = $true
                    break
                }
                Start-Sleep -Milliseconds 200
                $waited += 200
            }
        } else {
            Start-Sleep -Seconds 2
        }
    }

    # final pass: which of the new process names are STILL running right now
    $currentNames = (Get-Process).ProcessName
    $candidates = $seen.Keys | ForEach-Object {
        [PSCustomObject]@{
            Name         = $_
            StillRunning = $currentNames -contains $_
            RunningTime  = [int]((Get-Date) - $seen[$_].FirstSeen).TotalSeconds
            Path         = ($seen[$_].Paths | Select-Object -First 1)
        }
    } | Sort-Object -Property @{Expression = "StillRunning"; Descending = $true }, @{Expression = "RunningTime"; Descending = $true }

    if ($candidates.Count -eq 0) {
        Write-Warn "No new processes were detected. Something may have gone wrong with the launch."
        return $null
    }

    Write-Host ""
    Write-Ok "Candidate processes found (most likely first):"
    $i = 1
    foreach ($c in $candidates) {
        $tag = if ($c.StillRunning) { "still running" } else { "exited" }
        Write-Host ("  [{0}] {1}.exe  ({2}, alive for ~{3}s)" -f $i, $c.Name, $tag, $c.RunningTime)
        $i++
    }
    Write-Host ""
    $choice = Read-Host "Which number is the REAL game (the one that stays running while you actually play)? Usually [1]"
    if ([string]::IsNullOrWhiteSpace($choice)) { $choice = "1" }
    $picked = $candidates[[int]$choice - 1]

    if (-not $picked.Path) {
        Write-Warn "Couldn't automatically resolve a full path for '$($picked.Name).exe'."
        $manualPath = Read-Host "Paste the full path to $($picked.Name).exe (find it in Task Manager > right-click > Open file location)"
        return $manualPath
    }
    return $picked.Path
}

# ---------------------------------------------------------------------------
# 5. Download and extract the latest OSOL release
# ---------------------------------------------------------------------------
function Install-Osol($targetFolder) {
    Write-Step "Downloading OSOL (OriginSteamOverlayLauncher)"
    if (-not (Test-Path $targetFolder)) {
        New-Item -ItemType Directory -Path $targetFolder -Force | Out-Null
    }
    $release = Invoke-RestMethod -Uri "https://api.github.com/repos/WombatFromHell/OriginSteamOverlayLauncher/releases/latest" -Headers @{ "User-Agent" = "PowerShell" }
    $asset = $release.assets | Where-Object { $_.name -like "*.zip" } | Select-Object -First 1
    if (-not $asset) { throw "Couldn't find a downloadable OSOL release asset." }

    $zipPath = Join-Path $targetFolder "osol_download.zip"
    Write-Info "Downloading $($asset.name)..."
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zipPath
    Expand-Archive -Path $zipPath -DestinationPath $targetFolder -Force
    Remove-Item $zipPath -Force
    Write-Ok "OSOL installed to $targetFolder"
}

# ---------------------------------------------------------------------------
# 6. Write the OSOL ini
# ---------------------------------------------------------------------------
function Write-OsolIni($folder, $launcherPath, $gamePath, $launcherUri) {
    $iniPath = Join-Path $folder "OriginSteamOverlayLauncher.ini"
    $content = @"
[Paths]
LauncherPath=$launcherPath
GamePath=$gamePath
LauncherArgs=
LauncherURI=$launcherUri
GameArgs=
MonitorPath=
PreLaunchExecPath=
PreLaunchExecArgs=
PostGameExecPath=C:\Windows\System32\taskkill.exe
PostGameExecArgs=/F /IM EpicWebHelper.exe /IM EOSOverlayRenderer-Win64-Shipping.exe /IM EOSOverlayRenderer-Win32-Shipping.exe
[Options]
ReLaunch=True
SkipLauncher=False
CloseLauncher=True
AutoGameLaunch=True
MinimizeLauncher=False
ElevateExternals=False
ForceKillExternals=False
PreGameLauncherWaitTime=20
PreGameWaitTime=0
PostGameWaitTime=0
ProcessAcquisitionTimeout=180
InterProcessAcquisitionTimeout=15
GameProcessAffinity=
GameProcessPriority=Normal
[Info]
ReleaseVersion=1.0.10.1
"@
    Set-Content -Path $iniPath -Value $content -Encoding UTF8
    Write-Ok "Wrote config to $iniPath"
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
Show-Banner -Color Magenta -Lines @(
    "EPIC GAMES -> STEAM SETUP WIZARD",
    "",
    "Sets up any installed Epic Games title to launch",
    "correctly from Steam, with working Steam Input/overlay",
    "",
    "github.com/theantipopau/epic-games-steam-setup",
    "Created by Matt Hurley - matthurley.dev"
)

Write-Step "Scanning installed Epic Games titles"
$games = Get-InstalledEpicGames
if ($games.Count -eq 0) {
    Write-Warn "No installed Epic games found. Make sure Epic Games Launcher is installed and at least one game is downloaded."
    exit 1
}

$i = 1
foreach ($g in $games) {
    Write-Host ("  [{0}] {1}" -f $i, $g.DisplayName)
    $i++
}
Write-Host ""
$gameChoice = Read-Host "Which game do you want to set up? (number)"
$game = $games[[int]$gameChoice - 1]
Write-Ok "Selected: $($game.DisplayName)"

$launcherExe = Find-EpicGamesLauncherExe
if (-not $launcherExe) {
    Write-Warn "Couldn't find EpicGamesLauncher.exe in the usual locations."
    $launcherExe = Read-Host "Paste the full path to EpicGamesLauncher.exe"
}

$script:launchUri = New-EpicLauncherUri $game
Write-Info "Launch URI: $($script:launchUri)"

# make sure Epic Games Launcher is running before we try to fire the URI
if (-not (Get-Process -Name "EpicGamesLauncher" -ErrorAction SilentlyContinue)) {
    Write-Step "Starting Epic Games Launcher"
    Start-Process $launcherExe
    Write-Info "Waiting for it to fully load and for you to be logged in..."
    Read-Host "Press Enter once Epic Games Launcher is open and you're logged in"
}

$gamePath = Watch-ForRealGameProcess $game.InstallLocation
if (-not $gamePath) {
    Write-Warn "Couldn't determine the game's real process automatically."
    $gamePath = Read-Host "Paste the full path to the game's real .exe manually"
}
Write-Ok "Using game process: $gamePath"

Write-Host ""
$defaultFolder = "C:\OSOL\$($game.DisplayName -replace '[^a-zA-Z0-9 ]','')"
$osolFolder = Read-Host "Where should OSOL be installed for this game? (default: $defaultFolder)"
if ([string]::IsNullOrWhiteSpace($osolFolder)) { $osolFolder = $defaultFolder }

Install-Osol $osolFolder
Write-OsolIni $osolFolder $launcherExe $gamePath $script:launchUri

Write-Step "Done!"
Write-Ok "OSOL is set up at: $osolFolder"
Write-Host ""
Write-Host "Last step (manual, in Steam):" -ForegroundColor Cyan
Write-Host "  1. Add a Non-Steam Game -> browse to:"
Write-Host "     $osolFolder\OriginSteamOverlayLauncher.exe" -ForegroundColor White
Write-Host "  2. Rename the shortcut to '$($game.DisplayName)'"
Write-Host "  3. Launch it from Steam / Big Picture / Steam Link"
Write-Host ""
Write-Warn "IMPORTANT: Do not put OSOL inside the game's own install folder -- anti-cheat"
Write-Warn "software can flag it. The folder above was chosen deliberately outside it."
