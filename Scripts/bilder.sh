#!/usr/bin/env bash
# Fotografiert die Watch-Seiten im Simulator (iPhone-Bilder machen die UI-Tests). Aufruf: Scripts/bilder.sh <Ordner mit gebauten Apps> <Zielordner>
set -uo pipefail
app="$1/Debug-watchsimulator/LichtstandWatch.app"; out=$2; mkdir -p "$out"
id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")
# Erste vorhandene Uhr aus einer Wunschliste
suche() { xcrun simctl list devices available -j | python3 -c "
import json,sys
names=[(x['name'],x['udid']) for r,l in json.load(sys.stdin)['devices'].items() if 'watchOS' in r for x in l]
for want in sys.argv[1:]:
    for name,udid in names:
        if want in name: print(udid); raise SystemExit
raise SystemExit('Kein passender Watch-Simulator: '+', '.join(sys.argv[1:]))" "$@"; }
fail=0
# Aufruf: fotografiere <Gerät> <Namensanfang> <Seite> …
fotografiere() {
  watch=$1; prefix=$2; shift 2
  xcrun simctl boot "$watch"; xcrun simctl bootstatus "$watch" -b >/dev/null
  xcrun simctl install "$watch" "$app" || exit 1
  for page in "$@"; do
    xcrun simctl terminate "$watch" "$id" >/dev/null 2>&1
    xcrun simctl launch "$watch" "$id" -pruefansicht "$page" -AppleLanguages '(de)' -AppleLocale de_DE >/dev/null || { echo "START FEHLGESCHLAGEN: $page"; fail=1; }
    sleep 5
    xcrun simctl io "$watch" screenshot "$out/$prefix-$page.png" >/dev/null 2>&1
    running=$(xcrun simctl spawn "$watch" launchctl list)      # erst sammeln: grep -q schließt die Leitung zu früh, das zählte als Absturz
    [[ $running == *"$id"* ]] || { echo "ABGESTÜRZT: $page"; fail=1; }
  done
  xcrun simctl shutdown "$watch"      # sonst bremst sie den iPhone-Simulator aus
}
normal=$(suche 'Series 11 (42mm)' 'Series 10 (42mm)' 'Series 11' 'Series 10' 'Apple Watch') || exit 1
fotografiere "$normal" watch leer stand beispiel energie stress nacht training wasser auswahl lauf steuerung beenden satz pause uebungen fertig anstrengung
# Die kleinste Uhr nur auf den dichten Seiten
if klein=$(suche '(40mm)' '(41mm)'); then fotografiere "$klein" watch-klein stand stress nacht wasser lauf steuerung satz pause anstrengung; fi
exit $fail
