# How it works

## The layers

| Layer | What it does |
|---|---|
| Rosetta 2 | Runs Intel code on Apple chips. `ROSETTA_ADVERTISE_AVX=1` tells the game that AVX instructions are available, which it wants |
| Wine 11 (Sikarugir build `WS12WineSikarugir11.0_1`) | Translates Windows system calls to macOS |
| D3DMetal 4.0 beta 4 (Apple, from Sikarugir's `Template-1.0.31`) | Translates DirectX 12 graphics to Metal |
| The bottle (`~/Games/Retold/bottle`) | A folder that acts as the Windows C: drive. Windows Steam and the game live here |
| `launch-retold.sh` and `fix/` | Our part: settings, fixes and the launcher |

## What we had to fix

**1. Wine 11 would not start any program.** This engine stops every program it starts unless `SikarugirAppWine11=1` is set. Sikarugir's own app normally sets it; our launcher does it instead.

**2. The game crashed at startup, and later closed itself after 2 to 3 minutes.** Both had the same cause. The game opens its own files with paths like `\??\GLOBALROOT\??\C:\...`. Windows understands that prefix, but this Wine does not and answers "file not found". First that crashed the game. Then it made the game's signature check on its own files fail, so the game quit with exit code 200 and no error message.

`fix/rosetta_nx_fix.c` is a small library loaded into Wine that drops the prefix, so Wine finds the file. The files are the real, unmodified ones, and the game's own checks still run. Nothing is skipped or switched off.

**3. "Unknown GPU Vendor" warning.** The game doesn't recognise the Mac's graphics chip, so D3DMetal presents itself as an AMD Radeon VII (`D3DM_VENDOR_ID`, `D3DM_DEVICE_ID`). The game also reads the GPU from the Windows registry, where Wine keeps writing the real Apple IDs. `gpu_sync` in the launcher keeps the two the same while the game starts.

**4. Opening the app did nothing.** A second `-applaunch` to a Steam that is already running is ignored, and leftover Wine processes block the next start. So the launcher stops everything first, starts Steam and the game fresh, and shuts them down after you quit.

**5. The game opened behind other windows.** macOS only lets the active app pass focus to another one. The app (`fix/app.swift`) waits for the game window and hands focus over. `fix/front.swift` does the same when `launch-retold.sh` is run from Terminal.

**6. Steam Service Error.** Steam's background service has to be registered in the bottle once: `steamservice.exe /install`. `setup.sh` does that.

**7. The camera notch covered the top of the game.** On a MacBook with a notch, macOS has two shapes of each screen size: one that runs up both sides of the camera, and a slightly shorter one that starts below it. `fix/notch.swift` switches to the short one before Wine starts, for example from 1512x993 to 1501x938, and macOS puts the old one back when the helper exits. The game just sees a normal screen.

Two earlier attempts failed. Making Wine report a shorter screen put mouse clicks 40 points off. Asking macOS to fit the game below the camera (`experiments/notch_fix.m`) was dropped because the game kept closing, although that may really have been problem 2.

**8. Steam's window was black on some Macs.** Seen on an M4 Max with macOS 26.6.2, but not on the M5 Pro with macOS 27. Steam's pages loaded, but nothing was drawn. Steam's browser (`steamwebhelper.exe`) uses a separate graphics process, and it seems that process could not draw into Steam's window there. Steam has no option to change that, so `fix/black-window/apply.sh` puts a small helper in place of `steamwebhelper.exe`. It starts the original, kept unmodified in `cef.real`, with `--in-process-gpu` added. The helper is padded to the original's size because Steam checks file sizes when it starts. `apply.sh undo` puts Steam's own file back.

Steam's own options `-cef-disable-gpu-compositing`, `-cef-force-opaque-backgrounds` and `-cef-disable-occlusion` did not help.

`steamwebhelper_wrap.exe` is built from `steamwebhelper_wrap.c`; the build command is at the top of `apply.sh`.

**9. Two Dock icons.** To macOS, the launcher app and the game (which runs inside Wine) are different programs, so each had its own icon. `fix/one_icon.m` is loaded into Wine and makes the game an "accessory" app, which has windows but no Dock icon. The launcher app stays open in its place: clicking it goes to the game, Quit is passed on to the game, and it closes when the game does. Only the game is changed this way, and only when it is started from the app. The app's picture is made on your Mac from the icon inside the installed game.

## Not solved, or not certain

- **"Unknown GPU vendor" message.** Fix 3 usually prevents it, but now and then the game reads the registry just after Wine has put the Apple IDs back. The game still runs.
- **Stutter.** There was a regular stutter, about once a second. The run where it was gone had the library's frame timer switched on, so the launcher keeps it on (`NXFIX_FRAMES`, `NXFIX_STATS`, writing to `/dev/null`). Why that would help is unknown, and it may be a coincidence. D3DMetal 3.0 made no difference.

## Tried and dropped

- Sikarugir Wine 10 (`WS12WineSikarugir10.0_8`) and the Game Porting Toolkit's own Wine: Steam or the game crashed.
- Starting Wine through `/usr/bin/timeout`, `nohup` and similar system tools: macOS removes the `DYLD_*` settings when it runs them, which silently switches our fix off.

## Building the fixes by hand

`setup.sh` does this for you.

```bash
clang -arch x86_64 -O2 -dynamiclib -o rosetta_nx_fix.dylib fix/rosetta_nx_fix.c -lobjc
```

```bash
clang -arch x86_64 -O2 -fobjc-arc -dynamiclib -o one_icon.dylib fix/one_icon.m
```

```bash
swiftc -O -o front fix/front.swift
```

```bash
swiftc -O -o notch fix/notch.swift
```

For troubleshooting, set `NXFIX_DEBUG=1`, or `NXFIX_FRAMES` / `NXFIX_STATS` to a file path, before running `launch-retold.sh`.
