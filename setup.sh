#!/bin/zsh
# Sets up Age of Mythology: Retold (your own Steam copy) on an Apple Silicon Mac.
#   ./setup.sh           do everything; safe to run again, finished steps are skipped
#   ./setup.sh finish    only the last part (after the game has been installed in Steam)
# Installs into ~/Games/Retold, or into $RETOLD_ROOT if that is set.
set -e
setopt pipefail

REPO="${0:A:h}"
ROOT="${RETOLD_ROOT:-$HOME/Games/Retold}"
ENGINE="$ROOT/engine"
DL="$ROOT/downloads"

# Exact versions this was built and played with. Newer ones may or may not work.
WINE_URL=https://github.com/Sikarugir-App/Engines/releases/download/v1.0/WS12WineSikarugir11.0_1.tar.xz
WINE_SHA=67e29fb3d74f363af39c69ba11f9b13a79812c5db07cf4748672658e4a200a0e
TMPL_URL=https://github.com/Sikarugir-App/Template/releases/download/v1.0/Template-1.0.31.tar.xz
TMPL_SHA=39f8d3ee1bfbb6f106cddef7a6106159b49d4ac5427e7f138f1284e7091a81f5
STEAM_URL=https://cdn.cloudflare.steamstatic.com/client/installer/SteamSetup.exe

step() { print -P "\n%B==> $1%b" }
die()  { print -u2 "\nStopped: $1"; exit 1 }

fetch() {   # url [sha256]
  local f="$DL/${1:t}"
  if [[ ! -f "$f" ]]; then
    print "Downloading ${1:t}"
    curl -fL --progress-bar -o "$f.part" "$1" || die "could not download $1"
    mv "$f.part" "$f"
  fi
  if [[ -n "$2" ]]; then
    [[ "$(shasum -a 256 "$f" | cut -d' ' -f1)" == "$2" ]] || die "$f does not match the expected checksum. Delete it and run setup again."
  fi
}

# The same environment the launcher uses, minus the game-specific parts.
wine_env() {
  export WINEPREFIX="$ROOT/bottle" WINEDEBUG=-all WINEMSYNC=1 WINEESYNC=1
  export SikarugirAppWine11=1 CX_ROOT="$ENGINE/wine"
  export DYLD_FALLBACK_LIBRARY_PATH="$ENGINE/wine/lib:$ENGINE/Frameworks:$ENGINE/Frameworks/GStreamer.framework/Libraries:/usr/lib:/usr/libexec:/usr/lib/system"
}
wine() { "$ENGINE/wine/bin/wine" "$@" </dev/null >/dev/null 2>&1 }
wait_wine() { "$ENGINE/wine/bin/wineserver" -w }

check_mac() {
  step "Checking this Mac"
  [[ "$(uname -m)" == arm64 ]] || die "this needs an Apple Silicon Mac (M1 or later)."
  (( ${$(sw_vers -productVersion)%%.*} >= 15 )) || die "this needs macOS 15 or later (it has only been tested on macOS 27)."
  arch -x86_64 /usr/bin/true 2>/dev/null || die "Rosetta is missing. Run this, then run setup again:
  softwareupdate --install-rosetta"
  xcode-select -p >/dev/null 2>&1 || die "Apple's command line tools are missing. Run this, then run setup again:
  xcode-select --install"
  mkdir -p "$ROOT" "$DL"
  local free=$(df -g "$ROOT" | awk 'NR==2 {print $4}')
  print "OK. Free disk space: ${free} GB (the whole thing takes about 40 GB)."
  [[ -d "$ROOT/bottle" ]] || (( free >= 45 )) || die "free up some space first; 45 GB or more is needed."
}

install_engine() {
  if [[ -x "$ENGINE/wine/bin/wine" && -d "$ENGINE/Frameworks" && -d "$ENGINE/renderer/d3dmetal" ]]; then
    step "Engine: already there"; return
  fi
  step "Engine: Wine 11 + Apple D3DMetal (about 270 MB to download)"
  print "D3DMetal is Apple's software, with its own licence. After this step you can read it at"
  print "$ENGINE/renderer/d3dmetal/License.rtf"
  fetch "$WINE_URL" "$WINE_SHA"
  fetch "$TMPL_URL" "$TMPL_SHA"
  local t="$ROOT/.unpack"
  rm -rf "$t"; mkdir -p "$t" "$ENGINE"
  tar -xJf "$DL/${WINE_URL:t}" -C "$t"
  tar -xJf "$DL/${TMPL_URL:t}" -C "$t"
  local c="$t/Template-1.0.31.app/Contents"
  [[ -d "$t/wswine.bundle" && -d "$c/Frameworks" && -d "$c/SharedSupport/renderer" ]] || die "the downloads are not laid out as expected."
  rm -rf "$ENGINE/wine" "$ENGINE/Frameworks" "$ENGINE/renderer"
  mv "$t/wswine.bundle" "$ENGINE/wine"
  mv "$c/Frameworks" "$ENGINE/Frameworks"
  mv "$c/SharedSupport/renderer" "$ENGINE/renderer"
  rm -rf "$t"
  # let wineserver find the support libraries next to it (changing it means signing it again)
  if ! otool -l "$ENGINE/wine/bin/wineserver" | grep -q '@loader_path/../../Frameworks'; then
    install_name_tool -add_rpath @loader_path/../../Frameworks "$ENGINE/wine/bin/wineserver" 2>/dev/null
    codesign --force -s - "$ENGINE/wine/bin/wineserver" 2>/dev/null
  fi
}

install_fixes() {
  step "Building the fixes and copying the launcher"
  mkdir -p "$ROOT/fix" "$ROOT/scripts"
  cp "$REPO/fix/rosetta_nx_fix.c" "$REPO/fix/front.swift" "$REPO/fix/notch.swift" "$REPO/fix/app.swift" "$REPO/fix/one_icon.m" "$ROOT/fix/"
  mkdir -p "$ROOT/fix/black-window"
  cp "$REPO/fix/black-window/"* "$ROOT/fix/black-window/"   # only copied; see "black window" in the README
  cp "$REPO/scripts/make-app.sh" "$REPO/scripts/make_icon.swift" "$ROOT/scripts/"
  clang -arch x86_64 -O2 -dynamiclib -o "$ROOT/fix/rosetta_nx_fix.dylib" "$ROOT/fix/rosetta_nx_fix.c" -lobjc
  clang -arch x86_64 -O2 -fobjc-arc -dynamiclib -o "$ROOT/fix/one_icon.dylib" "$ROOT/fix/one_icon.m"
  codesign --force -s - "$ROOT/fix/rosetta_nx_fix.dylib" "$ROOT/fix/one_icon.dylib" 2>/dev/null
  swiftc -O -o "$ROOT/fix/front" "$ROOT/fix/front.swift"
  swiftc -O -o "$ROOT/fix/notch" "$ROOT/fix/notch.swift"
  if [[ -f "$ROOT/launch-retold.sh" ]] && ! cmp -s "$REPO/launch-retold.sh" "$ROOT/launch-retold.sh"; then
    cp "$ROOT/launch-retold.sh" "$ROOT/launch-retold.sh.bak-$(date +%Y%m%d-%H%M%S)"
  fi
  cp "$REPO/launch-retold.sh" "$ROOT/launch-retold.sh"
  chmod +x "$ROOT/launch-retold.sh" "$ROOT/scripts/make-app.sh"
}

make_bottle() {
  wine_env
  if [[ -f "$ROOT/bottle/system.reg" ]]; then
    step "Windows folder (bottle): already there"
  else
    step "Creating the Windows folder (bottle)"
    WINEDLLOVERRIDES="mscoree,mshtml=" wine wineboot --init || die "Wine could not create $ROOT/bottle"
    wait_wine
    wine winecfg -v win10
    wine reg add 'HKCU\Software\Wine\WineDbg' /v ShowCrashDialog /t REG_DWORD /d 0 /f
    wait_wine
  fi
  if [[ -n "$(find "$ROOT/bottle/drive_c/Program Files (x86)/Steam" -maxdepth 1 -iname steam.exe 2>/dev/null)" ]]; then
    step "Steam for Windows: already there"
  else
    step "Installing Steam for Windows (from Valve)"
    fetch "$STEAM_URL"
    wine "$DL/SteamSetup.exe" /S || die "the Steam installer failed."
    wait_wine
  fi
}

finish() {
  wine_env
  local steam="$ROOT/bottle/drive_c/Program Files (x86)/Steam"
  [[ -f "$steam/steamapps/appmanifest_1934680.acf" ]] || die "Age of Mythology: Retold is not installed in this Steam yet. Install it, then run: ./setup.sh finish"
  step "Closing Steam and registering its background service"
  "$ROOT/launch-retold.sh" stop
  wine 'C:\Program Files (x86)\Steam\bin\steamservice.exe' /install || print "(the service did not register; if you see a 'Steam Service Error', run ./setup.sh finish again)"
  "$ENGINE/wine/bin/wineserver" -k || true
  step "Making the app"
  "$ROOT/scripts/make-app.sh"
  print -P "\n%BDone.%b Open 'Age of Mythology Retold' in the Applications folder inside your home folder."
}

if [[ "$1" == finish ]]; then finish; exit; fi
check_mac
install_engine
install_fixes
make_bottle
if [[ ! -f "$ROOT/bottle/drive_c/Program Files (x86)/Steam/steamapps/appmanifest_1934680.acf" ]]; then
  [[ -n "$RETOLD_NO_STEAM" ]] && exit 0      # for testing: stop before opening Steam
  step "Opening Steam"
  "$ROOT/launch-retold.sh" steam
  print "Steam updates itself first, so its window can take a few minutes to show up. Then, in Steam:
  1. Sign in with the account that owns Age of Mythology: Retold.
  2. Install the game (about 35 GB) and wait until it says PLAY. Don't press PLAY.
  3. Come back here and press Return."
  read -r "?"
fi
finish
