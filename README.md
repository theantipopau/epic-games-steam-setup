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

1. Click the green **Code** button near the top of this page → **Download ZIP** (or
   grab the zip from the [Releases page](../../releases) for a fixed, tested version).
2. Extract it anywhere, e.g. your Desktop.
3. Double-click **`Run-Setup.bat`** (not the `.ps1` file directly — double-clicking a
   `.ps1` just opens it as text in Windows; the `.bat` file runs it properly and
   keeps the window open so you can read everything, including any errors).
   - If Windows shows a blue "Windows protected your PC" warning, click **More
     info** → **Run anyway** — this is normal for any script downloaded from the
     internet that isn't signed with a paid certificate. You do **not** need to
     change any Windows settings beyond this.
4. Follow the on-screen prompts:
   - Pick which installed Epic game to set up from the numbered list.
   - It'll open Epic Games Launcher if it isn't already running — make sure you're
     logged in, then press Enter.
   - It launches the game for you and asks you to press Enter once you're at the
     title screen / main menu (**don't close the game yet**).
   - It shows a list of new processes that appeared, with the most likely "real
     game" one listed first — usually you can just press Enter to accept `[1]`.
   - It downloads OSOL and writes the config automatically.
5. At the end it prints a folder path — in Steam, click **Add a Non-Steam Game**,
   browse to the `OriginSteamOverlayLauncher.exe` inside that folder, and rename the
   shortcut to your game's name.
6. Launch it from Steam, Big Picture, or Steam Link.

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

- **Wrong process picked / OSOL says the game "exited" immediately when you know it's
  still running:** re-run the wizard and pick a different candidate from the list
  next time, or manually edit `GamePath=` in the generated
  `OriginSteamOverlayLauncher.ini` to point at the correct exe (find it via Task
  Manager → right-click the real game process while it's running → **Open file
  location**).
- **No installed Epic games found:** make sure Epic Games Launcher is installed and
  at least one game is fully downloaded (not just added to your library).
- **Steam still shows "Playing" after you've quit:** this usually means OSOL is
  watching the wrong process — see the first bullet above.
- Check OSOL's own `OriginSteamOverlayLauncher_Log.txt` (created in the same folder
  once you first launch the game through Steam) for OSOL's own diagnostic output.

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
