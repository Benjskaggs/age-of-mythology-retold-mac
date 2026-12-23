#!/bin/zsh
# Makes "Age of Mythology Retold.app" in ~/Applications (or $RETOLD_APPS): a small app that runs the launcher.
# The icon is drawn on this Mac from the artwork Steam has already saved; without it the app gets a plain icon.
set -e
ROOT="${0:A:h:h}"
APP="${RETOLD_APPS:-$HOME/Applications}/Age of Mythology Retold.app"
ART="$ROOT/bottle/drive_c/Program Files (x86)/Steam/appcache/librarycache/1934680"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
print -r -- "#!/bin/zsh
exec ${(q)ROOT}/launch-retold.sh \"\$@\"" > "$APP/Contents/MacOS/Retold"
chmod +x "$APP/Contents/MacOS/Retold"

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
<key>LSUIElement</key><true/>
</dict></plist>
P

hero=$(find "$ART" -name library_hero.jpg 2>/dev/null | head -1)
logo=$(find "$ART" -name logo.png 2>/dev/null | head -1)
if [[ -n "$hero" && -n "$logo" ]]; then
  t=$(mktemp -d); mkdir "$t/AppIcon.iconset"
  if swift "$ROOT/scripts/make_icon.swift" "$hero" "$logo" "$t/icon.png"; then
    for s in 16 32 128 256 512; do
      sips -z $s $s "$t/icon.png" --out "$t/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
      sips -z $((s*2)) $((s*2)) "$t/icon.png" --out "$t/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
    done
    iconutil -c icns -o "$APP/Contents/Resources/AppIcon.icns" "$t/AppIcon.iconset"
  fi
  rm -rf "$t"
else
  print "No Steam artwork found yet, so the app has a plain icon. Open the game's page in Steam once, then run $0 again."
fi
codesign --force -s - "$APP"
print "Made $APP"
