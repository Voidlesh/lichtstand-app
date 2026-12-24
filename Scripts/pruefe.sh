#!/usr/bin/env bash
# Schnelle Prüfungen ohne Xcode. Läuft unter Linux und macOS.
set -uo pipefail
cd "$(dirname "$0")/.."
fail=0
report() { echo "FEHLER: $1"; echo "$2" | sed 's/^/  /'; fail=1; }
src=(App Watch Widgets WatchWidgets WidgetsGemeinsam WidgetsAnsichten KomplikationAnsichten Packages/LichtstandKit/Sources)

hits=$(grep -rnE 'Color\((red|hue|white|hex|\.sRGB)|#colorLiteral|\.foregroundStyle\(\.(red|green|blue|orange|yellow|purple|pink|mint|teal|cyan|indigo)\)' "${src[@]}" --include='*.swift' | grep -v 'LichtstandUI/Theme.swift')
[ -n "$hits" ] && report "Farbe außerhalb von Theme.swift. Lösung: Farbton aus Theme benutzen." "$hits"

hits=$(grep -rnEi 'TODO|FIXME|coming soon|bald verfügbar|demnächst|lorem ipsum|Button\([^)]*\) *\{ *\}|action: *\{ *\}' "${src[@]}" --include='*.swift')
[ -n "$hits" ] && report "Unfertige Stelle. Lösung: fertig bauen oder aus der Oberfläche nehmen." "$hits"

hits=$(grep -rniE '\bbevel\b|\bwhoop\b|\boura\b' "${src[@]}" --include='*.swift')
[ -n "$hits" ] && report "Fremder Markenname im Code. Lösung: eigene Bezeichnung." "$hits"

hits=$(grep -rnE '(^|[^A-Za-z])TextField\(' App --include='*.swift' | grep -vE 'TextField\(leise:')
[ -n "$hits" ] && report "Platzhalter zu blass. Lösung: TextField(leise: …) benutzen." "$hits"

# Jede gespeicherte Messgröße aus DayRecord braucht eine Stelle, die sie zeigt oder rechnet. Gesucht wird der Zugriff auf einen
# Wert (record.steps, \.steps); gleichnamige enum-Fälle, Trainings (workout., w.) und das Bereinigen mit inRange zählen nicht.
kit=Packages/LichtstandKit/Sources/LichtstandKit
hits=""
for name in $(sed -n '/struct DayRecord/,/init(/p' "$kit/Modelle/Koerperdaten.swift" | grep -v '{ ' | sed -nE 's/^ *public var ([A-Za-z0-9]+):.*/\1/p'); do
  [ "$name" = day ] && continue
  grep -rhE "\.$name([^A-Za-z0-9_]|\$)" App/Bereiche "$kit/Rechnung" --include='*.swift' | grep -vF "$name = inRange(" \
    | grep -oE "(\\\\|[A-Za-z0-9_\$)]+[]?!]*)\.$name([^A-Za-z0-9_]|\$)" | grep -qvE '^(workout|w|[A-Z][A-Za-z]*)[?!]?\.' || hits+="$name"$'\n'
done
[ -n "$hits" ] && report "Messgröße in DayRecord, die niemand benutzt. Lösung: in App/Bereiche zeigen (z. B. TrendMetric) oder in $kit/Rechnung verrechnen, sonst aus DayRecord und HealthRead entfernen." "${hits%$'\n'}"

# App Store Connect lehnt Apps ab, die diese Schnittstellen benutzen und den Grund nicht in PrivacyInfo.xcprivacy nennen.
# Jedes Target braucht den Eintrag selbst, gemeinsamer Code zählt für alle Targets, die ihn enthalten.
hits=""
begruendet() {      # Aufruf: begruendet <Kategorie> <Suchmuster>
  local target dirs
  for target in App Watch Widgets WatchWidgets; do
    dirs=("$target" Packages/LichtstandKit/Sources)
    case $target in Widgets) dirs+=(WidgetsGemeinsam WidgetsAnsichten) ;; WatchWidgets) dirs+=(WidgetsGemeinsam KomplikationAnsichten) ;; esac
    grep -rqE "$2" "${dirs[@]}" --include='*.swift' || continue
    grep -qs "NSPrivacyAccessedAPICategory$1<" "$target/PrivacyInfo.xcprivacy" || hits+="$target: $1"$'\n'
  done
}
begruendet UserDefaults 'UserDefaults|@AppStorage|@SceneStorage'
begruendet SystemBootTime 'systemUptime|mach_absolute_time'
begruendet FileTimestamp '\.creationDate|\.modificationDate|[cC]ontentModificationDate|fileModificationDate|attributesOfItem'
begruendet DiskSpace 'volumeAvailableCapacity|volumeTotalCapacity|systemFreeSize|systemSize'
begruendet ActiveKeyboards 'activeInputModes'
[ -n "$hits" ] && report "Schnittstelle ohne Begründung für Apple. Lösung: Kategorie und Grund in <Target>/PrivacyInfo.xcprivacy eintragen (Vorlage: App/PrivacyInfo.xcprivacy)." "${hits%$'\n'}"

if command -v swiftc >/dev/null; then
  # Einzeln, weil Dateinamen in verschiedenen Targets doppelt vorkommen dürfen.
  out=$(find "${src[@]}" UITests -name '*.swift' -print0 | xargs -0 -n 1 -P 4 swiftc -frontend -parse 2>&1 | grep -E 'error:')
  [ -n "$out" ] && report "Syntaxfehler" "$out"
fi
[ $fail = 0 ] && echo "Alles in Ordnung."
exit $fail
