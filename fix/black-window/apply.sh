#!/bin/zsh
# Fixes black Steam windows: makes Steam's steamwebhelper.exe run with --in-process-gpu.
# Run again if a Steam update brings the black window back.   apply.sh undo  = restore Steam's own file.
# Helper source: steamwebhelper_wrap.c. Built with:
#   zig cc (0.17.1) -target x86_64-windows-gnu -O2 -s -municode -Wl,--subsystem,windows -o steamwebhelper_wrap.exe steamwebhelper_wrap.c
set -e
HERE="${0:A:h}"; ROOT="${RETOLD_ROOT:-${HERE:h:h}}"
CEF="$ROOT/bottle/drive_c/Program Files (x86)/Steam/bin/cef"
W="$CEF/cef.win64"; N="$CEF/cef.real"; WRAP="$HERE/steamwebhelper_wrap.exe"
[[ -f "$W/steamwebhelper.exe" ]] || { print -u2 "Steam's steamwebhelper.exe not found in $W"; exit 1 }
# any version of the helper (it contains the folder name cef.real; Steam's own file does not)
is_helper() { LC_ALL=C tr -d '\000' <"$1" | LC_ALL=C grep -qa 'cef\.real' }
is_current() { head -c $(stat -f %z "$WRAP") "$W/steamwebhelper.exe" | cmp -s - "$WRAP" }
stop() { [[ -x "$ROOT/launch-retold.sh" ]] && "$ROOT/launch-retold.sh" stop; return 0 }

if [[ "$1" == undo ]]; then
  is_helper "$W/steamwebhelper.exe" || { print "Steam's own file is already in place."; exit 0 }
  stop; cp -p "$N/steamwebhelper.exe" "$W/steamwebhelper.exe"; print "Restored Steam's own file."; exit 0
fi
is_current && { print "The fix is already in place."; exit 0 }
stop
mkdir -p "$N"
for f in "$W"/*; do b="${f:t}"; [[ "$b" == steamwebhelper.exe || "$b" == debug.log ]] || ln -sfn "../cef.win64/$b" "$N/$b"; done
# keep Steam's own file, but never replace it with an older version of the helper
is_helper "$W/steamwebhelper.exe" || cp -p "$W/steamwebhelper.exe" "$N/steamwebhelper.exe"
[[ -f "$N/steamwebhelper.exe" ]] && ! is_helper "$N/steamwebhelper.exe" || { print -u2 "Steam's own file is missing from $N; nothing changed."; exit 1 }
# same length as the original: Steam checks file sizes when it starts
cp "$WRAP" "$W/steamwebhelper.exe.new"
truncate -s $(stat -f %z "$N/steamwebhelper.exe") "$W/steamwebhelper.exe.new"
mv "$W/steamwebhelper.exe.new" "$W/steamwebhelper.exe"
print "Fix applied. Open Steam with: $ROOT/launch-retold.sh steam"
