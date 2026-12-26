#!/usr/bin/env bash
# Fotografiert die Watch-Seiten im Simulator (iPhone-Bilder machen die UI-Tests). Aufruf: Scripts/bilder.sh <Ordner mit gebauten Apps> <Zielordner> [nur Seiten, die so beginnen]
set -uo pipefail
app="$1/Debug-watchsimulator/LichtstandWatch.app"; out=$2; nur=${3:-}; mkdir -p "$out"
id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")
min=$(/usr/libexec/PlistBuddy -c 'Print MinimumOSVersion' "$app/Info.plist")
# Erste Uhr aus einer Wunschliste, auf der die App läuft: Auf manchen Macs liegen auch Uhren mit älterem watchOS
suche() { xcrun simctl list devices available -j | python3 -c "
import json,sys
num=lambda v: [int(t) for t in v.split('.')]
names=[(x['name'],x['udid']) for r,l in json.load(sys.stdin)['devices'].items() if 'watchOS-' in r and num(r.split('watchOS-')[1].replace('-','.'))>=num(sys.argv[1]) for x in l]
for want in sys.argv[2:]:
    for name,udid in names:
        if want in name: print(udid); raise SystemExit
raise SystemExit('Kein passender Watch-Simulator: '+', '.join(sys.argv[2:]))" "$min" "$@"; }
fail=0
# Aufruf: fotografiere <Gerät> <Namensanfang> <Seite> …
# Zusätze an der Seite: „+gross“ mit großer Schrift, „+unten“ bis ans Ende gescrollt.
fotografiere() {
  watch=$1; prefix=$2; shift 2
  xcrun simctl boot "$watch"; xcrun simctl bootstatus "$watch" -b >/dev/null
  xcrun simctl install "$watch" "$app" || exit 1
  for page in "$@"; do
    [[ $page == "$nur"* ]] || continue
    options=()
    [[ $page == *+gross* ]] && options+=(-UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityM)
    [[ $page == *+unten* ]] && options+=(-unten)
    xcrun simctl terminate "$watch" "$id" >/dev/null 2>&1
    xcrun simctl launch "$watch" "$id" -pruefansicht "${page%%+*}" -AppleLanguages '(de)' -AppleLocale de_DE ${options[@]+"${options[@]}"} >/dev/null || { echo "START FEHLGESCHLAGEN: $page"; fail=1; }
    sleep 5
    xcrun simctl io "$watch" screenshot "$out/$prefix-${page//+/-}.png" >/dev/null 2>&1
    # Ganz nach unten gerollt darf neben der Uhrzeit nichts durchscheinen.
    [[ $page != *+unten* ]] || python3 "$(dirname "$0")/uhrkopf.py" "$out/$prefix-${page//+/-}.png" || fail=1
    running=$(xcrun simctl spawn "$watch" launchctl list)      # erst sammeln: grep -q schließt die Leitung zu früh, das zählte als Absturz
    [[ $running == *"$id"* ]] || { echo "ABGESTÜRZT: $page"; fail=1; }
  done
  xcrun simctl shutdown "$watch"      # sonst bremst sie den iPhone-Simulator aus
}
wecker=(wecker weckerleer weckerproblem weckerstumm weckerstellt weckerweit weckerakku weckereinmal weckerlauscht weckerklingelt weckerstopp weckersendet weckeraus weckeroffline weckernoch weckerunklar weckermorgen
  weckerproblem+unten weckerakku+unten weckerstumm+unten weckerlauscht+unten
  # Große Schrift nur für den Wecker: Ihn liest man im Halbschlaf.
  wecker+gross weckerproblem+gross weckerproblem+gross+unten weckerakku+gross weckerklingelt+gross weckerklingelt+gross+unten
  weckerunklar+gross weckerunklar+gross+unten weckernoch+gross weckernoch+gross+unten weckeroffline+gross weckeroffline+gross+unten)
normal=$(suche 'Series 11 (42mm)' 'Series 10 (42mm)' 'Series 11' 'Series 10' 'Apple Watch') || exit 1
fotografiere "$normal" watch leer stand beispiel energie stress nacht training wasser auswahl lauf steuerung beenden satz pause uebungen fertig anstrengung \
  "${wecker[@]}"
# Die kleinste Uhr nur auf den dichten Seiten
if klein=$(suche '(40mm)' '(41mm)'); then fotografiere "$klein" watch-klein stand stress nacht wasser lauf steuerung satz pause anstrengung \
  "${wecker[@]}"; fi
exit $fail
