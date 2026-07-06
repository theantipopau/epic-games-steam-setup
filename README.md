<h1 align="center">Epic Games → Steam Setup Wizard</h1>

<p align="center">
  <img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-blue.svg">
  <img alt="PowerShell" src="https://img.shields.io/badge/PowerShell-5.1%2B-5391FE?logo=powershell&logoColor=white">
  <img alt="Platform" src="https://img.shields.io/badge/platform-Windows-0078D6?logo=windows&logoColor=white">
  <a href="https://matthurley.dev"><img alt="Created by Matt Hurley" src="https://img.shields.io/badge/created%20by-Matt%20Hurley-informational"></a>
</p>

<p align="center">
  An interactive script that sets up any installed <b>Epic Games Store</b> title to
  launch correctly as a non-Steam game in Steam — with working Steam Input/overlay —
  instead of hitting entitlement or anti-cheat errors from launching the game's exe
  directly.
</p>

---

No coding experience needed — this asks you questions and does the setup for you.

## The problem this solves

If you've tried adding an Epic Games Store game to Steam as a non-Steam game by just
pointing Steam at the game's own `.exe`, you've probably hit one of:

- The game refuses to start, or shows an entitlement/ownership error
- It hangs forever on a loading/anti-cheat screen
- [OSOL](https://github.com/WombatFromHell/OriginSteamOverlayLauncher) (the tool that
  actually makes Steam Overlay/Input work with non-Steam games) technically launches
  it, but Steam still shows the game as "Running" long after you've quit, or shows it
  as closed while you're still playing

This all comes down to two things:
1. Epic-purchased games need to be launched through a specific
   `com.epicgames.launcher://...` URI so Epic hands the game a valid session — running
   the raw exe skips that entirely.
2. Many Epic games (especially Unreal Engine titles with anti-cheat) have a
   short-lived *bootstrap* executable that exits in seconds after handing off to a
   completely different, differently-named process that's the actual long-running
   game. If you tell OSOL to watch the wrong one, it thinks the game already closed.

Working these two things out by hand means digging through Epic's local manifest
files for cryptic IDs, and watching Task Manager during a launch to see which process
actually sticks around. This wizard automates both.

## What it does

1. Reads Epic Games Launcher's local manifest files to list your installed titles.
2. Builds the correct launch URI for whichever one you pick.
3. Launches the game once and watches running processes to figure out which one is
   the *real* long-running game process, versus a short-lived bootstrap stub.
4. Downloads the latest [OSOL](https://github.com/WombatFromHell/OriginSteamOverlayLauncher)
   release and writes out a working config for it automatically.
5. Tells you exactly what to add to Steam as a non-Steam game.

This was built after using it to successfully fix launch issues with *Hell Let
Loose* (Epic + EasyAntiCheat) — the general recipe applies to plenty of other Epic
titles with similar anti-cheat/bootstrap setups.

## Setup

### Before you start

- Make sure the Epic game you want to set up is fully **downloaded and installed**
  (not just added to your library).
- Have about 5 minutes free — at one point the wizard briefly launches the actual
  game and asks you to play until you reach a menu, so it can figure out which
  process is the real game.
- You'll be going back and forth between two windows: the black wizard window, and
  the game itself. The wizard's window is titled **"Epic Games -> Steam Setup
  Wizard"** in your taskbar — look for that when it's time to switch back.

### Steps

1. Click the green **Code** button near the top of this page → **Download ZIP** (or
   grab the zip from the [Releases page](../../releases) for a fixed, tested version).
2. Right-click the downloaded zip → **Extract All...** → pick a folder you won't
   delete later (e.g. your Desktop).
3. Open that extracted folder and double-click **`Run-Setup.bat`**.
   - **Do not** double-click `Setup-EpicGameForSteam.ps1` directly — Windows just
     opens `.ps1` files as text by default instead of running them. `Run-Setup.bat`
     is the one that actually starts the wizard.
   - If Windows shows a blue "Windows protected your PC" warning, click **More
     info** → **Run anyway**. This is normal and expected for any script downloaded
     from the internet that isn't signed with an expensive code-signing
     certificate — it does not mean anything is wrong. You do not need to change
     any Windows security settings.
4. A black window titled "Epic Games -> Steam Setup Wizard" opens and walks you
   through 6 numbered steps on-screen:
   1. **Pick your game** — type the number next to it in the list, press Enter.
   2. **Epic Games Launcher** — if it's not already open, the wizard opens it for
      you. Wait until you can see your game library, then press Enter in the
      wizard window (not in Epic Games Launcher).
   3. **Identifying the real game process** — the wizard tells you it's about to
      launch the game. Press Enter, then just play normally until you reach a
      main menu or loading screen. Then **switch back to the wizard window** and
      press any key — the game keeps running, you don't need to close it.
   4. **Picking the right process** — the wizard shows a short numbered list of
      candidates; the correct one is almost always `[1]` and already marked "still
      running now", so you can usually just press Enter.
   5. **Installing OSOL** — happens automatically, no input needed.
   6. **Final step** — the wizard prints a boxed set of instructions with a folder
      path. This is the one manual step left.
5. Following that final on-screen box: in Steam, click **Add a Non-Steam Game**,
   browse to the `OriginSteamOverlayLauncher.exe` path it showed you, and rename the
   new shortcut to your game's name.
6. Launch it from Steam, Big Picture, or Steam Link like any other game.

### What the wizard's console output looks like

For reference, here's roughly what step 3 (the important one) looks like on screen —
so you know you're on track:

```
=== Step 3 of 6: Identifying the real game process ===

Here's what's about to happen:
  1. This window will remember everything currently running on your PC.
  2. Hell Let Loose will then launch automatically -- a new window/game will pop up.
  3. Play until you reach the main menu or a loading screen (a minute or two is fine).
  4. Switch back to THIS window (look for 'Epic Games -> Steam Setup Wizard' in your
     taskbar) and press Enter here -- not in the game -- to continue.
  You do NOT need to close the game -- just leave it running and come back here.

Press Enter when you're ready to begin (this launches the game): _
```

...and once you've come back and pressed a key to stop watching:

```
New processes that appeared since the game launched (most likely the real
game is listed first):

  [1] HLLEpicGamesStore-Win64-Shipping.exe  -  still running now, alive for about 47 seconds
  [2] Launch_HLL.exe  -  already exited, alive for about 9 seconds

Pick the one that's actually the game you were just playing -- usually the top
one marked 'still running now'. If unsure, just press Enter to accept [1].

Which number is the real game? [1]: _
```

## How the process-detection step works

<details>
<summary>Click to expand — not needed to use the tool, just for the curious</summary>

The wizard takes a snapshot of every running process ID before launching the game,
then polls the process list every couple of seconds while you play up to the main
menu. Any process that appears which wasn't in the baseline gets tracked, along with
how long it's stayed alive and whether it's still running by the time you press
Enter to stop.

Bootstrap/anti-cheat stub executables typically show up and then exit within seconds
of the real game process starting, so sorting candidates by "still running" first,
then by how long they've survived, reliably surfaces the actual game process at the
top of the list — which is exactly what you want OSOL to monitor instead of the stub.

</details>

## Troubleshooting

**The window flashed and closed / I couldn't read an error message**
Make sure you're running `Run-Setup.bat`, not the `.ps1` directly — the batch file
keeps the window open with a "Press any key to continue" at the end even if
something goes wrong. If you're still not seeing it, right-click `Run-Setup.bat` →
**Edit** and check it wasn't accidentally modified.

**"No installed Epic games found"**
Epic Games Launcher must actually be installed, and at least one game fully
downloaded — just adding a game to your library/wishlist isn't enough, since the
wizard reads local install manifests that only exist once a game is on disk.

**I typed the wrong number by mistake**
Just close the window (or let it finish) and run `Run-Setup.bat` again from the
start — nothing from a previous run is left half-configured; each run is independent
and safe to redo as many times as you like.

**The wizard says "No new processes were detected"**
This means it didn't see anything new appear after launching the game — usually
because the game took longer than expected to actually start, Epic Games Launcher
showed an update/login prompt that needs your attention, or something blocked the
launch entirely. Try again, and make sure Epic Games Launcher doesn't need you to
click through anything first.

**Wrong process picked, or OSOL says the game "exited" immediately when you know
it's still running**
Two options:
- Re-run the wizard (`Run-Setup.bat`) and pick a different numbered candidate at
  step 4 this time.
- Or manually edit `GamePath=` in the generated `OriginSteamOverlayLauncher.ini`
  (found in the OSOL folder the wizard told you about) to point at the correct
  `.exe`. To find it: while the game is running, open Task Manager
  (`Ctrl+Shift+Esc`) → **Details** tab → find the game's process → right-click →
  **Open file location** → copy the full path from the address bar and append the
  `.exe` filename.

**Steam still shows "Playing" long after I've quit the game**
This is the same underlying issue as above — OSOL is watching the wrong process
name. Fix it the same way.

**Download of OSOL failed / "Couldn't find a downloadable OSOL release asset"**
This step needs an internet connection to github.com. If your antivirus or firewall
is blocking PowerShell from making web requests, temporarily allow it and run the
wizard again — it always downloads fresh, so there's nothing to clean up first. If
it still fails, download OSOL manually from its
[releases page](https://github.com/WombatFromHell/OriginSteamOverlayLauncher/releases)
and extract it into the folder the wizard told you it would use.

**The game itself won't launch correctly from Steam after setup is done**
This wizard only handles the *setup*; the actual launching is done by OSOL every
time you click play. Check `OriginSteamOverlayLauncher_Log.txt`, created in the OSOL
folder the first time you launch through Steam — it logs exactly what happened at
each stage and is usually very clear about where things went wrong. OSOL's own
[wiki](https://github.com/WombatFromHell/OriginSteamOverlayLauncher/wiki) is also a
good resource for launcher-specific quirks beyond what this wizard automates.

**I want to set up a second game, or redo a game I already set up**
Just run `Run-Setup.bat` again — pick the (other) game from the list. Each game gets
its own separate OSOL folder and its own Steam shortcut, so setting up multiple
games doesn't conflict with each other.

## Notes / limitations

- **Never place OSOL inside the game's own install folder** — the wizard installs it
  to a separate folder deliberately, since some anti-cheat software flags wrapper
  executables sitting alongside the game.
- Assumes the default Epic Games Launcher install path. If yours is different, the
  wizard will ask you to paste the correct path.
- The process-detection step works best if you let the game load all the way to a
  menu before pressing Enter — stopping too early may miss the real process if it
  hasn't fully started yet.
- Not affiliated with Epic Games, Valve, or the developers of any specific game.
  Automates setting up an already-installed, legitimately-owned game's official
  launch mechanism through [OSOL](https://github.com/WombatFromHell/OriginSteamOverlayLauncher) —
  nothing here bypasses DRM, authentication, or ownership checks.

## Credits

Depends entirely on [OSOL (OriginSteamOverlayLauncher)](https://github.com/WombatFromHell/OriginSteamOverlayLauncher)
by WombatFromHell for the actual launching/monitoring — this wizard just automates
the setup work around it.

Created by [Matt Hurley](https://matthurley.dev).

## Contributing

Issues and PRs welcome, especially reports of which games this works well for (or
doesn't) — that'll help build out a list of known-good configs over time.

## License

MIT — see [LICENSE](LICENSE).
