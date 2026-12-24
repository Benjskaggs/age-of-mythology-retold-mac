#!/bin/zsh
# Makes "Age of Mythology Retold.app" in ~/Applications (or $RETOLD_APPS): a small app that runs the launcher.
# The icon is made on this Mac from the installed game's own icon; without the game the app gets a plain icon.
set -e
ROOT="${0:A:h:h}"
APP="${RETOLD_APPS:-$HOME/Applications}/Age of Mythology Retold.app"
GAME="$ROOT/bottle/drive_c/Program Files (x86)/Steam/steamapps/common/Age of Mythology Retold/AoMRT_s.exe"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# keep the id of an app that is already there, so an icon kept in the Dock still belongs to it
id=$(plutil -extract CFBundleIdentifier raw "$APP/Contents/Info.plist" 2>/dev/null) || id=local.retold-launcher
# build next to the old one and swap, so a copy that is in use is not overwritten
swiftc -O -o "$APP/Contents/MacOS/Retold.new" "$ROOT/fix/app.swift"
mv -f "$APP/Contents/MacOS/Retold.new" "$APP/Contents/MacOS/Retold"

cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleDisplayName</key><string>Age of Mythology Retold</string>
<key>CFBundleName</key><string>Age of Mythology Retold</string>
<key>CFBundleExecutable</key><string>Retold</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIdentifier</key><string>local.retold-launcher</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
</dict></plist>
P
plutil -replace CFBundleIdentifier -string "$id" "$APP/Contents/Info.plist"
plutil -insert RetoldRoot -string "$ROOT" "$APP/Contents/Info.plist"

if [[ -f "$GAME" ]]; then
  t=$(mktemp -d); mkdir "$t/AppIcon.iconset"
  if swift "$ROOT/scripts/make_icon.swift" "$GAME" "$t/icon.png"; then
    for s in 16 32 128 256 512; do
      sips -z $s $s "$t/icon.png" --out "$t/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
      sips -z $((s*2)) $((s*2)) "$t/icon.png" --out "$t/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
    done
    iconutil -c icns -o "$APP/Contents/Resources/AppIcon.icns" "$t/AppIcon.iconset"
  fi
  rm -rf "$t"
else
  print "The game is not installed yet, so the app has a plain icon. Run $0 again after installing it."
fi
codesign --force -s - "$APP"
touch "$APP"
print "Made $APP"
