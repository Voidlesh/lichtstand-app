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

# Zwei gleichnamige Dateien in einem Modul brechen den Bau mit „multiple producers“, das zeigt sonst erst Xcode.
hits=""
for modul in App Watch "Widgets WidgetsGemeinsam WidgetsAnsichten" "WatchWidgets WidgetsGemeinsam KomplikationAnsichten" Packages/LichtstandKit/Sources/*; do
  for name in $(find $modul -name '*.swift' | sed 's|.*/||' | sort | uniq -d); do hits+="$name in $modul"$'\n'; done
done
[ -n "$hits" ] && report "Zwei Dateien mit gleichem Namen im selben Modul. Lösung: eine umbenennen." "${hits%$'\n'}"

if command -v swiftc >/dev/null; then
  # Einzeln, weil Dateinamen in verschiedenen Targets doppelt vorkommen dürfen.
  out=$(find "${src[@]}" UITests -name '*.swift' -print0 | xargs -0 -n 1 -P 4 swiftc -frontend -parse 2>&1 | grep -E 'error:')
  [ -n "$out" ] && report "Syntaxfehler" "$out"
fi
[ $fail = 0 ] && echo "Alles in Ordnung."
exit $fail
