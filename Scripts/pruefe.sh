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

hits=$(grep -rnE '"[^"]*\bCoach\b[^"]*"' App Watch Widgets* --include='*.swift')
[ -n "$hits" ] && report "„Coach“ in der Oberfläche. Lösung: „Assistent“ schreiben, zwei Wörter für dasselbe verwirren." "$hits"

hits=$(grep -rnE '(^|[^A-Za-z])TextField\(' App --include='*.swift' | grep -vE 'TextField\(leise:')
[ -n "$hits" ] && report "Platzhalter zu blass. Lösung: TextField(leise: …) benutzen." "$hits"

# Das fällt sonst erst beim Bau auf dem Mac auf: `swiftc -parse` lässt es durch. Klammerinhalt zählt nicht, darin stehen auch sonst Kommas.
hits=$(grep -rnE '@(State|Binding|Bindable|FocusState|GestureState|ScaledMetric|Environment|AppStorage|SceneStorage|AccessibilityFocusState)\b.*\bvar ' "${src[@]}" --include='*.swift' \
  | sed -E -e 's#//.*##' -e ':a' -e 's/\([^()]*\)|\[[^][]*\]|<[^<>]*>|"[^"]*"//g' -e 'ta' | grep -E '\bvar [^{;]*,')
[ -n "$hits" ] && report "Zwei Werte hinter einem @State oder ähnlichem, das übersetzt Swift nicht. Lösung: je Wert eine eigene Zeile." "$hits"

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

# Geschützte Daten: Ihre Namen sind überall verboten, außer in einer festen Liste von Dateien. Eine weitere Datenart ist ein
# weiterer Aufruf. Durchsucht werden alle Swift-Dateien außer Tests, auch in neuen Ordnern. Eine Datei aus der Liste oder ein
# Ordner aus `src`, den es nicht mehr gibt, ist ein Fehler, damit nichts still veraltet.
for path in "${src[@]}" UITests; do [ -d "$path" ] || report "Ordner fehlt. Lösung: src in Scripts/pruefe.sh anpassen." "$path"; done
# In den Einstiegsdateien zählen nur diese Ausdrücke nicht, alles andere darin wird geprüft.
entries='^App/Bereiche/(Einstellungen/(EinstellungenView|RechnungView)|Heute/(ErholungView|HeuteView|Vitaldiagramm)|Koerper/KoerperView|Tagebuch/(TagebuchVerwalten|TagebuchView)|Assistent/FreieAntwort)\.swift:'
fixed='Zyklus(Einstieg|Zeile|Hinweis|Blatt|EinstellungenView)\(|ZyklusText\.exportNote|settings\.cycle\.(isOn|onToday)|userData\.own\.cycle\.isEmpty|entersLab|LaborEintragView\(|LaborAbschnitt\(|Formel heißt PhenoAge|Neun Laborwerte nach PhenoAge'
# Die beiden Symbolnamen und die Übungs-ID des Fahrrad-Crunch werden vor der Suche entfernt, der Rest der Zeile zählt.
code=$(find . -name '*.swift' -not -path '*/.*' -not -path '*/Tests/*' -not -path './UITests/*' -not -path './build/*' -print0 \
  | xargs -0 grep -HnE '' | sed -E -e 's#^\./##' -e 's/figure\.(outdoor|indoor)\.cycle//g' -e 's/"bicycle-crunch"//g' -e "\\#$entries# s#$fixed##g")

# Aufruf: guarded <Name> <Muster> <Lösung> <erlaubte Datei oder Ordner/> …
guarded() {
  local name=$1 pattern=$2 fix=$3 path found="" missing=""; shift 3
  for path in "$@"; do [ -e "$path" ] || missing+="$path"$'\n'; done
  [ -n "$missing" ] && report "$name: Datei aus der Erlaubnisliste fehlt. Lösung: Liste in Scripts/pruefe.sh anpassen." "${missing%$'\n'}"
  found=$(grep -E "$pattern" <<<"$code" | awk -F: -v allowed="$*" 'BEGIN { n = split(allowed, list, " ") }
        { for (i = 1; i <= n; i++) if ($1 == list[i] || (list[i] ~ /\/$/ && index($1, list[i]) == 1)) next; print }')
  [ -n "$found" ] && report "$name außerhalb des geschützten Bereichs. Lösung: $fix" "$found"
}

kit=Packages/LichtstandKit/Sources/LichtstandKit
guarded "Laborwerte" \
  '[Ll]ab[A-Z]|[a-z]Lab([^a-z]|$)|Labor[A-Z]|[Pp]henoAge|laborwerte' \
  "Laborwerte und das Alter aus Blutwerten bleiben in App/Bereiche/Labor und gehen nie an Coach, Uhr, Widgets, Mitteilungen oder Austausch." \
  App/Bereiche/Labor/ "$kit"/Daten/{Laborwerte,Laborliste}.swift "$kit"/Rechnung/{Laborverlauf,PhenoAge}.swift \
  "$kit"/Daten/{Ablage,DemoDaten,EigeneDaten}.swift App/Kern/Pruefansicht.swift

health=Packages/LichtstandKit/Sources/LichtstandHealth
guarded "Zyklusdaten" \
  '[Cc]ycle([A-Z0-9_]|[^A-Za-z0-9_]|$)|[a-z]Cycle|[Zz]yklus[A-Z]|[Mm]enstrual|[Cc]ontraceptive|[Pp]regnancy|[Ll]actation|[Oo]vulation|[Cc]ervical[A-Z]|[Ss]exualActivity' \
  "Zyklusdaten bleiben im Zykluskalender und gehen nie an Coach, Widgets, Uhr, Mitteilungen oder Austausch." \
  App/Bereiche/Zyklus/ App/Kern/ZyklusStand.swift "$health"/HealthCycle.swift \
  "$kit"/Modelle/ZyklusDaten.swift "$kit"/Rechnung/{Zyklus,ZyklusSchreiben,ZyklusFragen}.swift "$kit"/Daten/DemoZyklus.swift \
  App/Kern/{AppModel,Pruefansicht}.swift "$health"/HealthChanges.swift "$kit"/Daten/{Ablage,EigeneDaten,PrivateWords}.swift

# Die Sammeltypen und ihre Dateien enthalten jede Datenart, auch ohne dass ihr Name fällt.
guarded "Sammlung aller eigenen Daten" \
  'UserCollections|CollectionFile|userData|zyklus\.json|(^|[^A-Za-z0-9_])(model|m|appModel)\.data([^A-Za-z0-9_.?!]|$)' \
  "Nur die einzelnen Felder benutzen, die wirklich gebraucht werden (model.data.profile)." \
  "$kit"/Daten/{EigeneDaten,Ablage}.swift Packages/LichtstandKit/Sources/LichtstandAktionen/Aktionen/Fuellung.swift App/Kern/{AppModel,LocalStore,ZyklusStand}.swift \
  App/Bereiche/Zyklus/ZyklusView.swift App/Bereiche/Einstellungen/EinstellungenView.swift

# Der Export enthält die offenen Einträge, deshalb gilt für ihn dasselbe.
guarded "Datenexport" 'UserExport' "Den Export erzeugen nur die Einstellungen." \
  "$kit"/Daten/Ablage.swift App/Bereiche/Einstellungen/{EinstellungenView,DatenExport}.swift

# Was nach außen geht (Aktionen, Export für die eigene KI, Vertrag mit dem Server), kennt nur den eigenen Datentyp aus dem Modul
# LichtstandAktionen. Gefüllt wird er allein in Fuellung.swift. Die Regel greift, sobald es eine der Stellen gibt.
actions=Packages/LichtstandKit/Sources/LichtstandAktionen
outside=()
for path in "$actions" App/Kern/{ActionHost.swift,Server} App/Bereiche/Verbinden App/Bereiche/Assistent/CoachKontext.swift "$kit"/Daten/Conversation.swift Vertrag; do [ -e "$path" ] && outside+=("$path"); done
hits=$(grep -rnE 'bloodGlucose|systolic|diastolic|bloodPressure' "${outside[@]}")
[ -n "$hits" ] && report "Blutzucker oder Blutdruck an einer Stelle, die nach außen geht. Lösung: weglassen, diese Werte verlassen die App nie." "$hits"
hits=$(grep -rnE '(^|[^A-Za-z])(DayRecord|UserProfile|EngineOutput|UserCollections|UserData|UserExport)([^A-Za-z]|$)' "$actions" --include='*.swift' | grep -v '^[^:]*/Fuellung\.swift:')
[ -n "$hits" ] && report "Sammeltyp in den Aktionen. Lösung: das einzelne Feld in ActionContext.swift ergänzen und nur in Fuellung.swift füllen." "$hits"
hits=$(grep -rniE 'zyklus|menstru|periode\b|eisprung|schwanger|verhütung|\b(cycle|ovulation|pregnan)|laborwert|phenoage|blutdruck|blutzucker|glucose|ferritin|cholesterin' Vertrag)
[ -n "$hits" ] && report "Geschützte Daten im Vertrag. Lösung: aus Katalog oder Beispiel entfernen und Scripts/vertrag.sh neu ausführen." "$hits"

# Als „selbst geschrieben“ gilt nur, was aus dem Eingabefeld kommt. Alles andere bereitet die App vor.
hits=$(grep -rnE '"[^"]*\bCoach\b[^"]*"' "${src[@]}" --include='*.swift')
[ -n "$hits" ] && report "„Coach“ in einem Text. Lösung: In der Oberfläche heißt er überall „Assistent“." "$hits"

hits=$(grep -rnE 'CoachQuestion\((typed|fixed):' App --include='*.swift' | grep -vE '^App/Bereiche/Assistent/(AssistentView|CoachGespraech|Kanarie)\.swift:')
[ -n "$hits" ] && report "Vorbereiteter Text als eigene Frage. Lösung: CoachQuestion(about:dated:tags:) benutzen, dann bleiben nicht freigegebene Einträge auf dem iPhone." "$hits"

# Claude antwortet nur über unseren Server, dessen Adresse aus der Bau-Einstellung kommt. Ins Netz für Claude geht nur ServerClient.swift.
hits=$(grep -rnE 'api\.anthropic\.com|x-api-key|anthropic-version|sk-ant-' "${src[@]}" Vertrag Config --include='*' | grep -v 'https://www.anthropic.com/legal')
[ -n "$hits" ] && report "Direkter Weg zu Anthropic. Lösung: ServerCall benutzen, die App kennt keinen Schlüssel." "$hits"
hits=$(grep -rnE '[a-z0-9]{8,}\.supabase\.(co|in)|sb_(publishable|secret)_|eyJhbGciOi' . --include='*.swift' --include='*.xcconfig' --include='*.plist' --include='*.yml' --include='*.md' --include='*.json' --exclude='Local.xcconfig' --exclude-dir=build --exclude-dir=.build)
[ -n "$hits" ] && report "Adresse oder Schlüssel des Servers im Repo. Lösung: nach Config/Local.xcconfig (SERVER_HOST, SERVER_KEY)." "$hits"
hits=$(grep -rnE 'ServerTransport|URLSession|URLRequest' App/Kern/Server App/Bereiche/Assistent App/Bereiche/Tagebuch/EssenSchaetzung.swift "$actions" --include='*.swift' | grep -vE '^(App/Kern/Server/(ServerClient|NachgestellterServer)|Packages/LichtstandKit/Sources/LichtstandAktionen/Gespraech/ServerSession)\.swift:')
[ -n "$hits" ] && report "Netzzugriff am Server vorbei. Lösung: über ServerZugang.shared.session, dort wird die Zustimmung geprüft." "$hits"

# Eine Fassung des Vertrags, die auf main liegt, ändert sich nie mehr: Ein Server kennt sie schon. Ohne main (Kopie, erster Klon) entfällt das.
for item in aktionen.json:contract:ActionCatalog.swift bereiche.json:schema:AreaExport.swift; do
  IFS=: read -r file key place <<<"$item"
  old=$(git -c safe.directory='*' show "origin/main:Vertrag/$file" 2>/dev/null) || continue
  number() { grep -m1 -E "^  \"$key\" : [0-9]+" | tr -dc 0-9; }
  [ "$(number <<<"$old")" = "$(number <"Vertrag/$file")" ] && [ "$old" != "$(<"Vertrag/$file")" ] \
    && report "Vertrag geändert, Nummer nicht. Lösung: \"$key\" in $place erhöhen, dann Scripts/vertrag.sh." "Vertrag/$file"
done

if command -v swiftc >/dev/null; then
  # Einzeln, weil Dateinamen in verschiedenen Targets doppelt vorkommen dürfen.
  out=$(find "${src[@]}" UITests -name '*.swift' -print0 | xargs -0 -n 1 -P 4 swiftc -frontend -parse 2>&1 | grep -E 'error:')
  [ -n "$out" ] && report "Syntaxfehler" "$out"
fi
[ $fail = 0 ] && echo "Alles in Ordnung."
exit $fail
