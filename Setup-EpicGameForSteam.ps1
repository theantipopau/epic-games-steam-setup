<#
    Epic Games -> Steam Setup Wizard
    github.com/theantipopau/epic-games-steam-setup
    Created by Matt Hurley - matthurley.dev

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

    Run this via Run-Setup.bat (double-click it) so you can see the prompts.
#>

$ErrorActionPreference = "Stop"

function Write-Step($msg, $stepNum, $totalSteps) {
    Write-Host ""
    Write-Host "=== Step $stepNum of $totalSteps`: $msg ===" -ForegroundColor Cyan
}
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

# Loops until the user enters a valid whole number in range, instead of crashing on
# a typo. Pressing Enter with nothing typed accepts $Default if one is given.
function Read-MenuChoice {
    param([string]$Prompt, [int]$Min, [int]$Max, [Nullable[int]]$Default = $null)
    while ($true) {
        $raw = Read-Host $Prompt
        if ([string]::IsNullOrWhiteSpace($raw) -and $Default -ne $null) { return $Default }
        if ($raw -match '^\s*\d+\s*$') {
            $n = [int]$raw
            if ($n -ge $Min -and $n -le $Max) { return $n }
        }
        Write-Warn "Please type just a number between $Min and $Max, then press Enter."
    }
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
            Write-Warn "Could not read one manifest file ($($_.Name)) -- skipping it, this is usually harmless."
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
function Watch-ForRealGameProcess($installLocation, $gameName) {
    Write-Host ""
    Write-Host "Here's what's about to happen:" -ForegroundColor White
    Write-Host "  1. This window will remember everything currently running on your PC."
    Write-Host "  2. $gameName will then launch automatically -- a new window/game will pop up."
    Write-Host "  3. Play until you reach the main menu or a loading screen (a minute or two is fine)."
    Write-Host "  4. Switch back to THIS window (look for 'Epic Games -> Steam Setup Wizard' in your"
    Write-Host "     taskbar) and press Enter here -- not in the game -- to continue."
    Write-Host "  You do NOT need to close the game -- just leave it running and come back here."
    Write-Host ""
    Read-Host "Press Enter when you're ready to begin (this launches the game)"

    $baseline = Get-Process | Select-Object -ExpandProperty Id
    $seen = @{}  # process name -> tracking info

    Write-Ok "Got it. Launching $gameName now..."
    Start-Process $script:launchUri
    Write-Host ""
    Write-Info "Watching for up to 3 minutes. Remember: play until you reach a menu, THEN come"
    Write-Info "back to THIS window and press any key to stop watching."
    Write-Host ""

    $deadline = (Get-Date).AddMinutes(3)
    $stopRequested = $false
    $canCheckKeys = $true
    try { [Console]::KeyAvailable | Out-Null } catch { $canCheckKeys = $false }
    if (-not $canCheckKeys) {
        Write-Warn "Can't detect keypresses in this window -- will just watch for the full 3 minutes automatically."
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

    Write-Host ""
    Write-Ok "Done watching."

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
        Write-Warn "No new processes were detected -- the game may not have actually launched."
        Write-Warn "You can still continue and enter the game's .exe path manually on the next screen."
        return $null
    }

    Write-Host ""
    Write-Host "New processes that appeared since the game launched (most likely the real"
    Write-Host "game is listed first):"
    Write-Host ""
    $i = 1
    foreach ($c in $candidates) {
        $tag = if ($c.StillRunning) { "still running now" } else { "already exited" }
        Write-Host ("  [{0}] {1}.exe  -  {2}, alive for about {3} seconds" -f $i, $c.Name, $tag, $c.RunningTime)
        $i++
    }
    Write-Host ""
    Write-Info "Pick the one that's actually the game you were just playing -- usually the top"
    Write-Info "one marked 'still running now'. If unsure, just press Enter to accept [1]."
    Write-Host ""
    $choice = Read-MenuChoice -Prompt "Which number is the real game?" -Min 1 -Max $candidates.Count -Default 1
    $picked = $candidates[$choice - 1]

    if (-not $picked.Path) {
        Write-Warn "Couldn't automatically figure out the full file path for '$($picked.Name).exe'."
        Write-Info "To find it: open Task Manager (Ctrl+Shift+Esc), find '$($picked.Name)' under the"
        Write-Info "Details tab, right-click it, choose 'Open file location', then copy the path from"
        Write-Info "the address bar and paste the full path (including the .exe filename) below."
        $manualPath = Read-Host "Full path to $($picked.Name).exe"
        return $manualPath
    }
    return $picked.Path
}

# ---------------------------------------------------------------------------
# 5. Download and extract the latest OSOL release
# ---------------------------------------------------------------------------
function Install-Osol($targetFolder) {
    if (-not (Test-Path $targetFolder)) {
        New-Item -ItemType Directory -Path $targetFolder -Force | Out-Null
    }
    Write-Info "Checking github.com for the latest OSOL release..."
    $release = Invoke-RestMethod -Uri "https://api.github.com/repos/WombatFromHell/OriginSteamOverlayLauncher/releases/latest" -Headers @{ "User-Agent" = "PowerShell" }
    $asset = $release.assets | Where-Object { $_.name -like "*.zip" } | Select-Object -First 1
    if (-not $asset) { throw "Couldn't find a downloadable OSOL release asset on GitHub." }

    $zipPath = Join-Path $targetFolder "osol_download.zip"
    Write-Info "Downloading $($asset.name)..."
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zipPath
    Write-Info "Extracting..."
    Expand-Archive -Path $zipPath -DestinationPath $targetFolder -Force
    Remove-Item $zipPath -Force
    Write-Ok "OSOL installed to: $targetFolder"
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
    Write-Ok "Wrote config file: $iniPath"
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
$TotalSteps = 6

Show-Banner -Color Magenta -Lines @(
    "EPIC GAMES -> STEAM SETUP WIZARD",
    "",
    "Sets up any installed Epic Games title to launch",
    "correctly from Steam, with working Steam Input/overlay",
    "",
    "github.com/theantipopau/epic-games-steam-setup",
    "Created by Matt Hurley - matthurley.dev"
)

Write-Host "This wizard will ask you a few questions and do the technical setup for you."
Write-Host "It takes about 3-5 minutes and involves briefly launching your game once."
Write-Host ""
Read-Host "Press Enter to begin"

# --- Step 1: pick a game ---------------------------------------------------
Write-Step "Finding your installed Epic Games titles" 1 $TotalSteps
$games = Get-InstalledEpicGames
if ($games.Count -eq 0) {
    Write-Warn "No installed Epic games were found."
    Write-Warn "Make sure Epic Games Launcher is installed and at least one game is fully"
    Write-Warn "downloaded (not just added to your wishlist/library)."
    Read-Host "`nPress Enter to close"
    exit 1
}

Write-Host ""
Write-Host "Found these installed titles:"
Write-Host ""
$i = 1
foreach ($g in $games) {
    Write-Host ("  [{0}] {1}" -f $i, $g.DisplayName)
    $i++
}
Write-Host ""
$gameChoice = Read-MenuChoice -Prompt "Type the number of the game you want to set up, then press Enter" -Min 1 -Max $games.Count
$game = $games[$gameChoice - 1]
Write-Ok "Selected: $($game.DisplayName)"

# --- Step 2: locate Epic Games Launcher and make sure it's running ---------
Write-Step "Preparing Epic Games Launcher" 2 $TotalSteps
$launcherExe = Find-EpicGamesLauncherExe
if (-not $launcherExe) {
    Write-Warn "Couldn't find EpicGamesLauncher.exe in the usual install location."
    $launcherExe = Read-Host "Paste the full path to EpicGamesLauncher.exe and press Enter"
}

$script:launchUri = New-EpicLauncherUri $game

if (-not (Get-Process -Name "EpicGamesLauncher" -ErrorAction SilentlyContinue)) {
    Write-Info "Epic Games Launcher isn't running yet -- starting it now..."
    Start-Process $launcherExe
    Write-Host ""
    Write-Host "A new window should appear. Once it's fully loaded and you're logged in"
    Write-Host "(you should see your library of games), come back here."
    Write-Host ""
    Read-Host "Press Enter once Epic Games Launcher is open and you're logged in"
} else {
    Write-Ok "Epic Games Launcher is already running -- good."
}

# --- Step 3: launch the game once and detect the real process --------------
Write-Step "Identifying the real game process" 3 $TotalSteps
$gamePath = Watch-ForRealGameProcess $game.InstallLocation $game.DisplayName
if (-not $gamePath) {
    Write-Host ""
    Write-Info "To find the game's .exe manually: open Task Manager (Ctrl+Shift+Esc), find the"
    Write-Info "game under the Details tab while it's running, right-click it, choose 'Open file"
    Write-Info "location', then copy the full path (including the .exe filename)."
    $gamePath = Read-Host "Paste the full path to the game's .exe"
}
Write-Ok "Will use this as the game's process: $gamePath"

# --- Step 4: choose install folder and install OSOL -------------------------
Write-Step "Installing OSOL" 4 $TotalSteps
Write-Host ""
$safeName = ($game.DisplayName -replace '[^a-zA-Z0-9 ]', '').Trim()
$defaultFolder = "C:\OSOL\$safeName"
Write-Host "OSOL (the tool that actually launches the game through Steam) needs its own"
Write-Host "folder -- NOT inside the game's own install folder (some anti-cheat software"
Write-Host "flags extra programs sitting next to the game)."
Write-Host ""
Write-Host "Suggested folder: $defaultFolder"
$osolFolder = Read-Host "Press Enter to use that, or type a different folder path"
if ([string]::IsNullOrWhiteSpace($osolFolder)) { $osolFolder = $defaultFolder }

Install-Osol $osolFolder

# --- Step 5: write the config -----------------------------------------------
Write-Step "Writing configuration" 5 $TotalSteps
Write-OsolIni $osolFolder $launcherExe $gamePath $script:launchUri

# --- Step 6: final instructions ---------------------------------------------
Write-Step "All done -- one manual step left in Steam" 6 $TotalSteps

Show-Banner -Color Green -Lines @(
    "FINAL STEP (do this in Steam):",
    "",
    "1. Steam Library -> Add a Non-Steam Game",
    "2. Browse to:",
    "   $osolFolder\OriginSteamOverlayLauncher.exe",
    "3. Rename the new shortcut to: $($game.DisplayName)",
    "4. Launch it from Steam, Big Picture, or Steam Link"
)

Write-Warn "Reminder: keep OSOL in the folder above -- don't move it into the game's own"
Write-Warn "install folder."
Write-Host ""
Write-Info "If the game doesn't launch correctly the first time from Steam, check"
Write-Info "'OriginSteamOverlayLauncher_Log.txt' in that same folder -- it records exactly"
Write-Info "what happened and usually makes the problem obvious."
Write-Host ""
Read-Host "Press Enter to close this window"
