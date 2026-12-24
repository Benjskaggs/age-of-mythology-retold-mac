# Age of Mythology: Retold on a Mac

Runs the Windows Steam version of Age of Mythology: Retold on an Apple Silicon Mac, using free compatibility layers and a few small fixes. There is no Mac version of the game.

**You need your own copy of the game on Steam.** This repo holds only our scripts and fixes: no game files, no Steam, no Wine and nothing from Apple. The setup script downloads Wine, Apple's graphics layer and Steam, and you install the game yourself through Steam. No game file is changed.

## What you need

- A Mac with an Apple chip (M1 or later) on macOS 15 or later. It has only been played on one Mac so far: an M5 Pro on macOS 27.
- About 45 GB of free space. The game itself is about 35 GB.
- A Steam account that owns the game.
- Rosetta and Apple's command line tools. In Terminal:

  ```bash
  softwareupdate --install-rosetta
  ```

  ```bash
  xcode-select --install
  ```

## Setup

1. Download this repo and go into its folder. (Or use the green **Code** button, **Download ZIP**, unzip it, type `cd ` in Terminal and drag the folder in.)

   ```bash
   git clone https://github.com/Benjskaggs/age-of-mythology-retold-mac.git && cd age-of-mythology-retold-mac
   ```

2. Run the setup:

   ```bash
   ./setup.sh
   ```

3. A Windows version of Steam opens. Sign in, install Age of Mythology: Retold, and wait until it says **PLAY**. Don't press PLAY; go back to Terminal and press Return.

4. Open **Age of Mythology Retold** from the Applications folder *inside your home folder* (in Finder: Shift-Command-H, then Applications). Always start the game from this app, not from Steam.

The game window usually takes 10 to 40 seconds to show up. Everything is installed in `~/Games/Retold`. If setup stops halfway, run it again; it skips what is already done.

## Updating

Quit the game, then run this in the folder you downloaded. It keeps your game and Steam sign-in and only replaces our launcher and fixes. (If you used the ZIP, download it again and run `./setup.sh` in the new folder.)

```bash
git pull && ./setup.sh
```

## If something goes wrong

| Problem | Try |
|---|---|
| The game won't start, or something is stuck | `~/Games/Retold/launch-retold.sh stop`, then open the app again |
| Steam needs a sign-in, an update or a file check | `~/Games/Retold/launch-retold.sh steam` |
| Steam's window is completely black | `~/Games/Retold/fix/black-window/apply.sh`, then `~/Games/Retold/launch-retold.sh steam`. Run it again if a Steam update brings the black window back |
| "Steam Service Error" | `./setup.sh finish` in this folder |
| You want to know what is running | `~/Games/Retold/launch-retold.sh status` |
| The app has a plain icon | Run `~/Games/Retold/scripts/make-app.sh` once the game is installed |
| A second Dock icon named "wine" stays after you quit | It was pinned by an older version. Right-click it, then Options, Remove from Dock |
| "Unknown GPU vendor" message at startup | It shows up now and then and is only a warning. Click OK, or quit and open the app again |
| Regular small stutters | Try turning VSync on in the game's video settings |

Logs: `~/Games/Retold/launcher.log` (what the launcher did) and `~/Games/Retold/last-run.log` (Wine and Steam).

## Known problems

- On a MacBook with a camera notch, the screen switches to a slightly shorter size while the game runs, so nothing hides behind the camera. Other windows may shift a little. To turn this off, run `touch ~/Games/Retold/keep-notch`.
- A game or Steam update could break this at any time.
- Online sign-in works, but nobody supports this setup officially, so online play is at your own risk.

## Don't share your installed copy

Don't send anyone your `~/Games/Retold` folder. `bottle` inside it holds your Steam and Xbox sign-in as well as the game. Share this repo instead.

## Uninstall

Quit the game, then move `~/Games/Retold` and `~/Applications/Age of Mythology Retold.app` to the Trash. This also removes any saves that are not in Steam Cloud, so check those first.

## What's in here

| File | What it is |
|---|---|
| `setup.sh` | Downloads and installs everything |
| `launch-retold.sh` | Starts Steam and the game with the right settings, and cleans up afterwards |
| `fix/rosetta_nx_fix.c` | The fix that keeps the game from crashing or closing itself |
| `fix/app.swift` | The app itself: starts the game and is its one Dock icon |
| `fix/one_icon.m` | Keeps the game from adding a second Dock icon |
| `fix/front.swift` | Brings the game window to the front when you start it from Terminal |
| `fix/black-window/` | Optional fix for Macs where Steam's window stays black |
| `scripts/` | Makes the app and its icon |
| `fix/notch.swift` | Keeps the game below the MacBook camera notch |
| `experiments/notch_fix.m` | An earlier notch fix that didn't work out. Not used |
| `docs/how-it-works.md` | How it works and how we got there |

## Credits

- [Sikarugir](https://github.com/Sikarugir-App/Sikarugir): the Wine 11 engine and support libraries. They don't support using the engine outside their own app, so please don't report problems with this setup to them.
- [Wine](https://www.winehq.org), and D3DMetal from Apple's Game Porting Toolkit, which has its own licence (a copy is installed at `~/Games/Retold/engine/renderer/d3dmetal/License.rtf`).

Age of Mythology: Retold belongs to Microsoft. This project has no connection to Microsoft, Valve or Apple.
