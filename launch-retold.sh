#!/bin/zsh
# Age of Mythology: Retold launcher: Wine + Apple D3DMetal.
# Usage: launch-retold.sh            start the game (or bring it to the front if it is already running)
#        launch-retold.sh steam      open Steam only (sign-in, updates, verify files)
#        launch-retold.sh stop       quit everything running in the bottle
#        launch-retold.sh status     say what is running
#
# What "start the game" does, and why:
#   1. If the game is already running, it is brought to the front and nothing else happens.
#   2. Otherwise everything left over in the bottle is stopped first. A second
#      "steam.exe -applaunch" does NOT hand off to a Steam that is already running under this
#      Wine (it exits silently), and leftover processes from an earlier run block or crash Steam.
#   3. Steam is started with -applaunch by a detached watcher. The app's own process turns into
#      fix/front, which waits for the game window and hands it the focus: macOS only lets the
#      active app (the launcher the user just opened) pass focus on, otherwise the game window
#      opens behind other apps or on another Space and it looks as if nothing happened.
#   4. While Steam starts, the DirectX adapter IDs in the registry are kept at the same
#      vendor/device the renderer reports (see gpu_sync), so the game shows no GPU warning.
#   5. If no game process shows up, an alert explains what happened and where the logs are.
#   6. When the game exits, Steam and Wine are shut down so the next start is clean.
#   7. On a MacBook with a camera notch, the screen is switched to the mode that starts below the
#      notch while the game runs (fix/notch). To turn that off: touch ~/Games/Retold/keep-notch

ROOT="${0:A:h}"                           # the folder this script is in (setup.sh puts it in ~/Games/Retold)
ENGINE="$ROOT/engine"                     # Sikarugir Wine 11 engine + Apple D3DMetal 4 (both from Sikarugir's free releases)
export WINEPREFIX="$ROOT/bottle"
WINE="$ENGINE/wine/bin/wine"
WINESERVER="$ENGINE/wine/bin/wineserver"
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:$ENGINE/wine/bin"
export DYLD_FALLBACK_LIBRARY_PATH="$ENGINE/wine/lib:$ENGINE/Frameworks:$ENGINE/Frameworks/GStreamer.framework/Libraries:/usr/lib:/usr/libexec:/usr/lib/system"
# Sikarugir's Wine 11 only starts child processes when this is set (normally set by Sikarugir.app)
export SikarugirAppWine11=1
export CX_ROOT="$ENGINE/wine"
# Retold opens its own files with "\??\GLOBALROOT\??\C:\..." paths, both through direct NT syscalls
# and through WinVerifyTrust (its DLL signature check). This Wine 11 can't resolve that prefix;
# fix/rosetta_nx_fix.dylib strips it for every file open (see fix/rosetta_nx_fix.c). Without the
# second part the signature check fails and the game exits by itself after 2-3 minutes (code 200).
export DYLD_INSERT_LIBRARIES="${RETOLD_DYLIB:-$ROOT/fix/rosetta_nx_fix.dylib}"
# Started from the app: the app stands in the Dock for the game, so the game needs no icon of its own
[[ -n "$RETOLD_ONE_ICON" && -f "$ROOT/fix/one_icon.dylib" ]] && DYLD_INSERT_LIBRARIES+=":$ROOT/fix/one_icon.dylib"
# Frame pacing: the run that was free of a ~1 s stutter wave was the one with the dylib's
# diagnostics switched on (cause not proven, see docs/how-it-works.md): NXFIX_FRAMES times every CAMetalLayer nextDrawable and puts a
# presented-handler on each drawable; NXFIX_STATS counts the copy-protection SIGILL traps. Keep both
# on by default, writing to /dev/null so nothing grows on disk. Set either to a file path to log.
# Build: clang -arch x86_64 -O2 -dynamiclib -o fix/rosetta_nx_fix.dylib fix/rosetta_nx_fix.c -lobjc
export NXFIX_FRAMES="${NXFIX_FRAMES:-/dev/null}"
export NXFIX_STATS="${NXFIX_STATS:-/dev/null}"
# D3DMetal: the engine swaps in Apple's d3d11/d3d12/dxgi from here
D3DM_DIR="${RETOLD_D3DMETAL:-$ENGINE/renderer/d3dmetal}"   # override to test another D3DMetal build
export WINEDLLPATH_D3DMETAL="$D3DM_DIR/wine"
export CX_D3DMETALPATH="$D3DM_DIR/external"
export D3DMETAL=1
export CX_APPLEGPTK_LIBD3DSHARED_PATH="$D3DM_DIR/external/libd3dshared.dylib"
STEAM='C:\Program Files (x86)\Steam\steam.exe'
APPID=1934680
GAME_EXE='AoMRT_s.exe'
LOG="${RETOLD_LOG:-$ROOT/last-run.log}"   # Wine/Steam output of the last start
LLOG="$ROOT/launcher.log"                 # what this script did (appended, trimmed)
LOCK="$ROOT/.launching"
MYTHLOG="$WINEPREFIX/drive_c/users/$USER/Games/Age of Mythology Retold/temp/Logs/MythLog.txt"
STEAMLOG="$WINEPREFIX/drive_c/Program Files (x86)/Steam/logs/console_log.txt"

# Wine
export WINEDEBUG=${WINEDEBUG:--all}
export WINEBOOT_HIDE_DIALOG=1
export WINE_LARGE_ADDRESS_AWARE=1
export WINEESYNC=1
export WINEMSYNC=1
# Rosetta: Retold wants AVX
export ROSETTA_ADVERTISE_AVX=1
# D3DMetal: present as an AMD Radeon VII so Retold accepts the GPU and picks sane defaults
GPU_VENDOR=0x1002
GPU_DEVICE=0x66af
export D3DM_VENDOR_ID=$GPU_VENDOR
export D3DM_DEVICE_ID=$GPU_DEVICE
export D3DM_DEVICE_DESCRIPTION="AMD Radeon VII"
export D3DM_SUPPORT_DXR=0
# set to 1 for Apple's FPS / GPU overlay
export MTL_HUD_ENABLED=${HUD:-0}

STEAM_FLAGS=(-silent -no-cef-sandbox -cef-disable-gpu -nobrowse -noautoopen)

say_log() { print -r -- "$(date '+%F %T') $*" >>"$LLOG" }
notify()  { osascript -e "display notification \"$1\" with title \"Age of Mythology Retold\"" >/dev/null 2>&1 }
alert()   { say_log "ALERT: $1 $2"
            osascript -e "display alert \"Age of Mythology Retold\" message \"$1\n\n$2\" as warning" >/dev/null 2>&1 & }

# PIDs of every process of *this* engine (not any other Wine on this Mac): they all map our ntdll.so
our_pids()  { lsof -t "$ENGINE/wine/lib/wine/x86_64-unix/ntdll.so" 2>/dev/null; pgrep -f "$ENGINE/wine/" 2>/dev/null }
game_pid()  { local p; for p in $(our_pids); do [[ "$(ps -p $p -o comm= 2>/dev/null)" == *"$GAME_EXE" ]] && { print $p; return 0 }; done; return 1 }
steam_pid() { local p; for p in $(our_pids); do [[ "$(ps -p $p -o comm= 2>/dev/null)" == *'\Steam\steam.exe' ]] && { print $p; return 0 }; done; return 1 }

stop_all() {
  [[ -n "$(our_pids)" ]] || return 0
  say_log "stopping the bottle"
  "$WINESERVER" -k >/dev/null 2>&1
  local i; for i in {1..20}; do [[ -z "$(our_pids)" ]] && break; sleep 0.5; done
  local left=($(our_pids))
  (( $#left )) && { say_log "force-killing leftovers: $left"; kill -9 $left 2>/dev/null; sleep 1 }
  return 0
}

# The game takes the GPU vendor/device for its "Unknown GPU Vendor" check from
# HKLM\Software\Microsoft\DirectX\{adapter}\VendorId / DeviceId, not from DXGI. Wine fills those in
# from the Mac's real GPU (and rewrites them whenever it rediscovers displays), so they disagree
# with the adapter D3DMetal presents. Make them agree. The keys are volatile (gone when Wine stops).
gpu_sync() {
  local out key line fixed=0
  out=$("$WINE" reg query 'HKLM\Software\Microsoft\DirectX' /s 2>/dev/null | tr -d '\r') || return 1
  local -A ven dev
  while IFS= read -r line; do
    case "$line" in
      HKEY_LOCAL_MACHINE*'\DirectX\'*) key="$line" ;;
      *VendorId*REG_DWORD*) [[ -n "$key" ]] && ven[$key]="${line##* }" ;;
      *DeviceId*REG_DWORD*) [[ -n "$key" ]] && dev[$key]="${line##* }" ;;
    esac
  done <<<"$out"
  (( ${#ven} )) || return 1
  for key in ${(k)ven}; do
    if (( ${ven[$key]} != GPU_VENDOR || ${dev[$key]:-0} != GPU_DEVICE )); then
      "$WINE" reg add "$key" /v VendorId /t REG_DWORD /d $(( GPU_VENDOR )) /f >/dev/null 2>&1
      "$WINE" reg add "$key" /v DeviceId /t REG_DWORD /d $(( GPU_DEVICE )) /f >/dev/null 2>&1
      say_log "gpu_sync: ${key##*\\} was ${ven[$key]}:${dev[$key]}, set to $GPU_VENDOR:$GPU_DEVICE"
      fixed=1
    fi
  done
  return 0
}

start_steam() {   # $@ = extra steam arguments. No nohup/timeout here: SIP-protected tools strip DYLD_* variables
  : >"$LOG"
  if [[ -n "$RETOLD_LOGFILTER" ]]; then   # debugging: keep only matching lines of a huge WINEDEBUG trace
    "$WINE" "$STEAM" "$@" </dev/null 2> >(LC_ALL=C grep -a --line-buffered -E "$RETOLD_LOGFILTER" >>"$LOG") >/dev/null &!
  else
    "$WINE" "$STEAM" "$@" </dev/null >>"$LOG" 2>&1 &!
  fi
}

# Become the focus helper (see fix/front.swift). It must not inherit the x86_64 Wine library
# settings. RETOLD_NOFRONT=1 skips it (for scripts that must not block).
front() {
  [[ -n "$RETOLD_NOFRONT" || ! -x "$ROOT/fix/front" ]] && exit 0
  exec env -u DYLD_INSERT_LIBRARIES -u DYLD_FALLBACK_LIBRARY_PATH "$ROOT/fix/front" --root "$ROOT" "$@" </dev/null >>"$LLOG" 2>&1
}

# Screen mode below the camera notch while the game runs (see fix/notch.swift). It must be set before
# Wine starts, so that Wine and the game only ever see that size. The helper ends with this watcher,
# and macOS then puts the old mode back.
NOTCH_PID=
notch_on() {
  [[ -x "$ROOT/fix/notch" && ! -e "$ROOT/keep-notch" ]] || return 0
  # one left from the previous game still holds the screen: let macOS put it back first
  pkill -f "$ROOT/fix/notch --watch" 2>/dev/null && sleep 2
  env -u DYLD_INSERT_LIBRARIES -u DYLD_FALLBACK_LIBRARY_PATH "$ROOT/fix/notch" --watch $$ </dev/null >>"$LLOG" 2>&1 &
  NOTCH_PID=$!
  sleep 2
}
notch_off() { [[ -n "$NOTCH_PID" ]] && kill $NOTCH_PID 2>/dev/null; NOTCH_PID=; return 0 }

# Runs detached from the app: start, watch, report, clean up afterwards.
supervise() {
  trap 'rmdir "$LOCK" 2>/dev/null; notch_off' EXIT
  local started=$SECONDS gp sp i
  stop_all
  notch_on
  say_log "starting Steam with -applaunch $APPID"
  notify "Starting Steam and the game. This takes about half a minute."
  start_steam "${STEAM_FLAGS[@]}" -applaunch $APPID

  # wait for the game process, keeping the GPU IDs right meanwhile
  local seen_steam=0
  while (( SECONDS - started < 180 )); do
    gp=$(game_pid) && break
    gpu_sync
    if steam_pid >/dev/null; then seen_steam=1
    elif (( seen_steam )) || (( SECONDS - started > 40 )); then
      alert "Steam stopped before the game started." "See $LOG and $STEAMLOG. Try opening the app again; if Steam needs you (sign-in, update, a dialog), run: $ROOT/launch-retold.sh steam"
      stop_all; return 1
    fi
    sleep 0.25
  done
  if [[ -z "$gp" ]]; then
    alert "Steam is running but the game did not start within 3 minutes." "Steam may be showing a dialog (update, cloud conflict, sign-in). Look for a Steam window, or see $STEAMLOG"
    return 1
  fi
  say_log "game process $gp started after $(( SECONDS - started )) s"
  rmdir "$LOCK" 2>/dev/null

  # keep the GPU IDs right until the game has read them (it logs the adapter right after)
  while (( SECONDS - started < 300 )); do
    gpu_sync
    [[ "$MYTHLOG" -nt "$LOG" ]] && grep -q 'Current Driver Version' "$MYTHLOG" 2>/dev/null && break
    kill -0 $gp 2>/dev/null || break
    sleep 0.25
  done
  if grep -q 'Unknown Driver Vendor' "$MYTHLOG" 2>/dev/null; then say_log "WARNING: game still reported an unknown GPU vendor"; fi

  # wait for the game to end, then shut the bottle down so the next start is clean
  while kill -0 $gp 2>/dev/null; do sleep 2; done
  local ran=$(( SECONDS - started ))
  notch_off
  say_log "game exited after $ran s"
  if (( ran < 90 )); then
    alert "The game closed ${ran} s after starting." "Game log: $MYTHLOG"
  fi
  sleep 20                                   # let Steam finish cloud sync
  game_pid >/dev/null || stop_all
  # keep launcher.log small
  tail -n 400 "$LLOG" >"$LLOG.tmp" 2>/dev/null && mv "$LLOG.tmp" "$LLOG"
}

case "$1" in
  stop)
    pkill -f "$ROOT/launch-retold.sh _supervise" 2>/dev/null   # its watcher would report this as a failed start
    stop_all; rmdir "$LOCK" 2>/dev/null
    exit 0 ;;
  status)
    if gp=$(game_pid); then print "game running (pid $gp)"
    elif sp=$(steam_pid); then print "Steam running (pid $sp), game not running"
    elif [[ -n "$(our_pids)" ]]; then print "leftover Wine processes: $(our_pids | tr '\n' ' ')"
    else print "nothing running"; fi
    exit 0 ;;
  steam)
    stop_all
    start_steam -no-cef-sandbox -cef-disable-gpu
    exit 0 ;;
  _supervise)
    supervise
    exit $? ;;
  *)
    if gp=$(game_pid); then
      say_log "game already running (pid $gp): bringing it to the front"
      front --pid $gp
    fi
    # one start at a time (double-clicks, impatient re-opens)
    if ! mkdir "$LOCK" 2>/dev/null; then
      if [[ -n "$(find "$LOCK" -maxdepth 0 -mmin -4 2>/dev/null)" ]] && pgrep -f 'launch-retold.sh _supervise' >/dev/null; then
        say_log "start already in progress"
        notify "Already starting, please wait."
        front --wait 240
      fi
      # stale lock from a start that died
      pkill -f 'launch-retold.sh _supervise' 2>/dev/null
      touch "$LOCK"
    fi
    # an older watcher may still be waiting to shut the bottle down after the last game: retire it
    pkill -f 'launch-retold.sh _supervise' 2>/dev/null
    "$0" _supervise </dev/null >>"$LLOG" 2>&1 &!
    front --wait 240 ;;
esac
