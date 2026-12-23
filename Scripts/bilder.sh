#!/usr/bin/env bash
# Fotografiert die Watch-Seiten im Simulator (iPhone-Bilder machen die UI-Tests). Aufruf: Scripts/bilder.sh <Ordner mit gebauten Apps> <Zielordner>
set -uo pipefail
app="$1/Debug-watchsimulator/LichtstandWatch.app"; out=$2; mkdir -p "$out"
id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")
watch=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
names=[(x['name'],x['udid']) for r,l in json.load(sys.stdin)['devices'].items() if 'watchOS' in r for x in l]
for want in ('Series 11 (42mm)','Series 10 (42mm)','Series 11','Series 10','Apple Watch'):
    for name,udid in names:
        if want in name: print(udid); raise SystemExit
raise SystemExit('Kein Watch-Simulator')") || exit 1
xcrun simctl boot "$watch"; xcrun simctl bootstatus "$watch" -b >/dev/null
xcrun simctl install "$watch" "$app" || exit 1
fail=0
for page in leer stand beispiel energie stress nacht training wasser auswahl lauf steuerung satz pause uebungen fertig anstrengung; do
  xcrun simctl terminate "$watch" "$id" >/dev/null 2>&1
  xcrun simctl launch "$watch" "$id" -pruefansicht "$page" -AppleLanguages '(de)' -AppleLocale de_DE >/dev/null || { echo "START FEHLGESCHLAGEN: $page"; fail=1; }
  sleep 5
  xcrun simctl io "$watch" screenshot "$out/watch-$page.png" >/dev/null 2>&1
  running=$(xcrun simctl spawn "$watch" launchctl list)      # erst sammeln: grep -q schließt die Leitung zu früh, das zählte als Absturz
  [[ $running == *"$id"* ]] || { echo "ABGESTÜRZT: $page"; fail=1; }
done
xcrun simctl shutdown "$watch"      # sonst bremst sie den iPhone-Simulator aus
exit $fail
