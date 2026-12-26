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

hits=$(grep -rnE '"[^"]*Anthropic (kann|löscht|speichert|behält)' App Packages/LichtstandKit/Sources --include='*.swift' | grep -v '/SharedWithClaude.swift:')
[ -n "$hits" ] && report "Eigener Satz zur Speicherfrist bei Anthropic. Lösung: SharedWithClaude.deletion oder deletionInFull, zwei Fassungen widersprechen sich." "$hits"

hits=$(grep -rnE '(^|[^A-Za-z])TextField\(' App --include='*.swift' | grep -vE 'TextField\(leise:')
[ -n "$hits" ] && report "Platzhalter zu blass. Lösung: TextField(leise: …) benutzen." "$hits"

# Die Umbruchwache misst nur. Ob gezeichneter Text trennt oder mit „…“ endet, entscheidet allein die Einstellung direkt am Text.
# Deshalb überall `Text.ganz`, außer der Text ist sicher einzeilig: „… mit 49 bis 69 % Belastung…“ stand so in einem Blatt. Uhr und Widgets zeichnen genauso.
hits=$(find App Watch WatchWidgets KomplikationAnsichten Widgets WidgetsAnsichten WidgetsGemeinsam Packages/LichtstandKit/Sources/LichtstandUI -name '*.swift' ! -name Umbruchwache.swift -print0 | xargs -0 perl Scripts/mehrzeilig.pl 2>&1)
[ -n "$hits" ] && report "Text mit Silbentrennung, er kann mit „…“ enden. Lösung: Text.ganz(…), Label(ganz: …, systemImage: …), Button(ganz: …) oder Toggle(ganz: …) benutzen, sonst den Titel als Text.ganz in label: { … }. Ist er sicher einzeilig: .lineLimit(1) direkt anhängen." "$hits"
# Ohne die Meldung bliebe es bei Trennstellen in jeder Schriftgröße, „umgerech-/net“ stand so in normaler Schrift da.
for file in App/LichtstandApp.swift Watch/LichtstandWatchApp.swift; do
  grep -q 'RootView()\.schriftgradMelden()' "$file" || report "Die App meldet ihre Schriftgröße nicht. Lösung: RootView().schriftgradMelden()." "$file"
done
# `Text.ganz` setzt schon einen Namen für VoiceOver und Bedientests. Welcher von zweien gilt, sagt SwiftUI nicht.
hits=$(find App Watch WatchWidgets KomplikationAnsichten Widgets WidgetsAnsichten WidgetsGemeinsam Packages/LichtstandKit/Sources/LichtstandUI -name '*.swift' -print0 | xargs -0 perl Scripts/mehrzeilig.pl --namen 2>&1)
[ -n "$hits" ] && report "Zwei Vorlese-Namen am selben Text. Lösung: Text.ganz(…, spoken: …) statt .accessibilityLabel(…) dahinter." "$hits"
# Der Grund bringt die Umbruchwache mit, ohne ihn meldet sich auf einer Seite niemand.
grep -q '\.umbruchwache()' Packages/LichtstandKit/Sources/LichtstandUI/Flaechen.swift && grep -q '\.umbruchwache()' App/Bereiche/Assistent/AntwortBausteine.swift \
  || report "Seitengrund oder Textblatt ohne Umbruchwache. Lösung: .umbruchwache() in pageBackground, nightSkyBackground und Textblatt anhängen." "Flaechen.swift, AntwortBausteine.swift"
# `Text.ganz` trennt nicht. Ein Wort, das in größter Schrift breiter als die Zeile ist, bricht dort ohne Trennstrich mitten durch.
# Ausgenommen sind Listen, in denen nur gesucht wird, Anfragen an den Server und Beispiele, die nur beim Entwickeln vorkommen.
hits=$(find App Watch WatchWidgets KomplikationAnsichten Widgets WidgetsAnsichten WidgetsGemeinsam Packages/LichtstandKit/Sources/Lichtstand{Kit,Aktionen,UI} -name '*.swift' | grep -vE '/(Einnahme|Fragen|HarmloseWoerter|Uebungssuche|ServerCall|ServerClient|FoodSearch|Abgleich|CoachDienste|Probefoto|Pruefansicht|KalenderEchtprobe|Trennstellen|Umbruchwache|[A-Za-z]*Beispiel|[A-Za-z]*Kanarie|Nachgestellte[A-Za-z]*)\.swift$' | tr '\n' '\0' | xargs -0 perl -CSD -Mutf8 -ne '
  BEGIN { open(my $f, "<:utf8", "Packages/LichtstandKit/Sources/LichtstandKit/Daten/Trennstellen.swift") or die; while (<$f>) { while (/(\p{L}+(?:\|\p{L}+)+)/g) { my $w = $1; $w =~ s/\|//g; $known{$w} = $known{ucfirst $w} = 1 } } }
  next if m{^\s*//} or /CFBundle|timeIntervalSince/; s/\\(\((?:[^()]++|(?1))*\))/ /g; s/\\n/ /g;
  while (/"((?:[^"\\]|\\.)*)"/g) { my $s = $1; next unless $s =~ / / or $s =~ /^\p{Lu}/; while ($s =~ /(\p{L}{11,})/g) { print "$ARGV: $1\n" unless $known{$1} } }' | sort -u)
[ -n "$hits" ] && report "Langes Wort ohne Trennstelle, in größter Schrift bricht es mitten durch. Lösung: in LineBreaks.longWords (Trennstellen.swift) mit „|“ an der Trennstelle eintragen." "$hits"

# Neben einem Zeichen passen in größter Schrift auf dem kleinen iPhone nur acht Buchstaben in eine Zeile.
hits=$(perl -0777 -ne '
  if ($ARGV =~ m{/Verbinden/|/(?:Hinausliste|ClaudeEinrichtung|RechercheKarte|PlanVorschlag|Aktionszeile)\.swift}) {
    while (/HStack(?:\([^\n{]*\))? \{\s*Image\(systemName/g) { my $n = 1 + (substr($_, 0, $-[0]) =~ tr/\n//); print "$ARGV:$n: Zeichen vor dem Text\n" } }
  while (/\bLabel(?: \{[^\n]*Text\.ganz\(|\(ganz:)(?:[^\n]*\n){1,4}/g) { my $s = $&; my $n = 1 + (substr($_, 0, $-[0]) =~ tr/\n//); pos($_) = $-[0] + 6;
    my $line = substr($_, rindex($_, "\n", $-[0]) + 1, 200);
    print "$ARGV:$n: Label\n" unless "$line$s" =~ /ZeichenUeberText|isAccessibilitySize|isLarge/ }' $(find App -name '*.swift'))
[ -n "$hits" ] && report "Zeichen neben dem Text, in größter Schrift bleibt dort zu wenig Platz. Lösung: ZeichenReihe { Image(…) } content: { … }, beim Label .labelStyle(ZeichenUeberText())." "$hits"
# Ein Stapel in einer Listenzeile teilte die Höhe falsch auf, der Name eines Lebensmittels endete mit „…“, obwohl Platz war.
hits=$(grep -rnF 'Text.ganz(food.name)' App --include='*.swift')
[ -n "$hits" ] && report "Name eines Lebensmittels von Hand gesetzt, in größter Schrift endet er mit „…“. Lösung: LebensmittelName(name:note:) benutzen." "$hits"
# Der Titel eines Hinweises ist fett und trennt nicht, in größter Schrift passen elf Buchstaben in eine Zeile.
hits=$(perl -CSD -Mutf8 -ne 'while (/(?:\.tell|HinweisFenster\.show)\(.*title: "([^"]*)"/g) { my $s = $1; print "$ARGV:$.: $s\n" if $s =~ /\p{L}{12,}/ } close ARGV if eof' $(find App -name '*.swift'))
[ -n "$hits" ] && report "Wort im Titel eines Hinweises zu lang, es bricht in größter Schrift mitten durch. Lösung: kürzer, etwa „Claude ist aus“." "$hits"

# iOS zeichnet ein niedriges Blatt auf rund 0,957 verkleinert, 44 Punkt sind dort nur noch 42.
hits=$(grep -rn 'presentationDetents(' App --include='*.swift')
[ -n "$hits" ] && report "Blatt mit eigener Höhe ohne größere Tippflächen. Lösung: .blattHoehe([…]) benutzen." "$hits"
hits=$(grep -rnE '[hH]eight: 44(, alignment: [^)]*)?\)\.contentShape\(\.rect\)' App Packages/LichtstandKit/Sources/LichtstandUI --include='*.swift')
[ -n "$hits" ] && report "Feste Tippfläche, in einem niedrigen Blatt ist sie zu klein. Lösung: .tapArea() oder .tapSquare() im Knopf." "$hits"

# In einem gezeichneten Kasten reagiert von allein nur die Textzeile. Zwei Punkt daneben öffnet sich keine Tastatur.
hits=$(perl -0777 -ne '
  while (/TextField\(leise:[^\n]*(?:\n\s+(?:\.|\/\/)[^\n]*)*/g) { my $s = $&; my $n = 1 + (substr($_, 0, $-[0]) =~ tr/\n//);
    print "$ARGV:$n: ", substr($s, 0, 90) =~ s/\n.*//sr, "\n" if $s =~ /\.(?:background|glassCard|frame\([^)]*minHeight)/ and $s !~ /tipp(?:Kasten|Zeile)|onTapGesture/ }' $(find App -name '*.swift'))
[ -n "$hits" ] && report "Eingabefeld in einem Kasten, dessen Rand nicht reagiert. Lösung: nach Rahmen und Hintergrund .tippKasten(\$fokus) oder .tippKasten() anhängen, in einer Formularzeile .tippZeile()." "$hits"

# „11:35“ und „Uhr“ standen in großer Schrift in zwei Zeilen. Antworttexte klebt `AntwortText` selbst zusammen.
hits=$(grep -rnE 'Format\.time\([^"]*\)( |\\u\{A0\})Uhr' App --include='*.swift' | grep -vE '^App/Bereiche/Assistent/(RegelCoach|FreieAntwort|CoachKontext)\.swift:')
[ -n "$hits" ] && report "Uhrzeit ohne festes Leerzeichen. Lösung: Format.clock(…) benutzen." "$hits"
# Eine Animation ohne Ende hält jeden Bedientest 60 Sekunden je Schritt auf und kostet Akku.
hits=$(grep -rn 'repeatForever' App Packages/LichtstandKit/Sources Widgets WidgetsAnsichten Watch WatchWidgets --include='*.swift')
[ -n "$hits" ] && report "Animation ohne Ende. Lösung: ProgressView oder eine Animation, die endet." "$hits"

# Nach einem schließenden Anführungszeichen bricht iOS vor einer Klammer nicht um. Beides zusammen gilt als ein Wort und wird mitten darin getrennt.
hits=$(grep -rnF '“ (' App/Bereiche/Verbinden App/Bereiche/Assistent/{Hinausliste,ClaudeEinrichtung}.swift --include='*.swift')
[ -n "$hits" ] && report "Klammer direkt hinter „…“, das bricht falsch um. Lösung: „…“ oder „…“ schreiben oder ein Wort dazwischensetzen." "$hits"

# Ohne Grund und Abstand liegt ein fester Knopf mitten auf dem Text dahinter. `safeAreaBar` von iOS hat selbst einen. Die Fußzeile der Weckerstellen und die Pausenleiste bringen ihren eigenen Grund mit.
hits=$(grep -rnE 'safeAreaInset\(edge: *\.bottom' App --include='*.swift' | grep -vE '^App/Bereiche/(Assistent/AntwortBausteine|Wecker/WeckerStellenSheet|Training/KraftView)\.swift:')
[ -n "$hits" ] && report "Leiste am unteren Rand ohne Grund. Lösung: .untenFest { … } benutzen, für ein Blatt mit Text Textblatt oder TagebuchBlatt." "$hits"

# Übergebene Handlungen dürfen fehlen. Mit eigenem Rand bliebe von der leeren Leiste ein dunkler Block mitten auf der Karte.
hits=$(perl -0777 -ne 'while (/\.untenFest(?:\([^\n]*\))? \{\s*(?:[A-Z]\w*\([^\n]*content: \w+\)|[A-Z]\w*(?:\([^\n]*\))? \{\s*\w+\(\)|\w+\(\))/g) { my $n = 1 + (substr($_, 0, $-[0]) =~ tr/\n//); print "$ARGV:$n\n" }' $(find App -name '*.swift'))
[ -n "$hits" ] && report "Leiste am unteren Rand mit übergebenen Handlungen, ohne Handlung bleibt ein dunkler Block stehen. Lösung: .untenFest(actions(), margins: …) { … } benutzen, dort steht dann gar nichts." "$hits"

# Auf der Uhr liefe Text sonst unter die Uhrzeit. Eine Liste mit eigenem Titel blendet watchOS selbst aus.
hits=$(grep -rnE '\bScrollView\b' Watch --include='*.swift' | grep -vE '^Watch/Seiten/WatchBausteine\.swift:')
[ -n "$hits" ] && report "Rollende Seite auf der Uhr, ihr Text läuft unter die Uhrzeit. Lösung: UhrRollseite { … } benutzen." "$hits"

# Fest in der Mitte verdeckte der Durchschnitt die Kurve.
hits=$(grep -rnE 'Text(\.ganz)?\("Ø' App --include='*.swift' | grep -v '^App/Bereiche/Heute/Durchschnittsmarke\.swift:')
[ -n "$hits" ] && report "Durchschnitt als eigene Beschriftung im Diagramm, sie verdeckt die Kurve. Lösung: MeanMeasure.place und .meanCapsule(…) benutzen." "$hits"

# Die Maske schnitte sonst auch den Seitengrund ab, und hinter der Kopfleiste würde es schwarz.
hits=$(grep -rnE '(lichtForm|pageBackground)\(.*unterLeisteAusblenden\(' App --include='*.swift')
[ -n "$hits" ] && report "Maske nach dem Seitengrund. Lösung: unterLeisteAusblenden() vor lichtForm(…) und pageBackground(…) schreiben." "$hits"
# Jede rollende Seite braucht die Maske, in den Ordnern Assistent und Verbinden und in jeder Datei, die sie schon benutzt. Gesucht wird sie hinter der
# schließenden Klammer. AssistentView blendet an einer Stelle für alle drei Seiten aus, GespraecheBeispiel gibt es nur beim Entwickeln.
[ "$(grep -c 'content\.unterLeisteAusblenden()' App/Bereiche/Assistent/AssistentView.swift)" = 1 ] || report "Dem Gespräch fehlt die Maske unter der Kopfleiste. Lösung: content.unterLeisteAusblenden()." App/Bereiche/Assistent/AssistentView.swift
hits=$({ find App/Bereiche/Assistent App/Bereiche/Verbinden -name '*.swift'; grep -rl 'unterLeisteAusblenden' App --include='*.swift'; } | sort -u | grep -vE '/(AssistentView|GespraecheBeispiel)\.swift$' | while read -r file; do
  awk '
    function indent(line) { match(line, /^ */); return RLENGTH }
    function done() { if (start && !masked) print FILENAME ":" start ": " head; start = 0 }
    start && ended && indent($0) >= 8 && indent($0) < depth && /^ *}/ { depth = indent($0) }  # die Maske darf auch an der Ansicht darum hängen
    start && ended && !(indent($0) > depth || (indent($0) == depth && substr($0, depth + 1) ~ /^(\.|}|\/\/|#)/)) && !/^#/ { done() }
    start && !ended && indent($0) == depth && substr($0, depth + 1, 1) == "}" { ended = 1 }
    start && ended && /unterLeisteAusblenden\(/ { masked = 1 }
    !start && /^ *(ScrollView|Form|List)( *\{|\()/ && !/\(\.horizontal/ {
      start = FNR; head = $0; sub(/^ */, "", head); depth = indent($0); masked = /unterLeisteAusblenden\(/; ended = /} *$|}\./
    }
    END { done() }' "$file"
done)
[ -n "$hits" ] && report "Rollende Seite ohne Maske: Ihr Text scheint unter Uhrzeit und Kopfleiste durch. Lösung: .unterLeisteAusblenden() hinter die schließende Klammer, vor lichtForm(…) oder pageBackground(…)." "$hits"

# iOS zeigt `confirmationDialog` als schmale Sprechblase ohne „Abbrechen“. Das passt nur zu einem kurzen, festen Satz.
hits=$(find App -name '*.swift' -print0 | xargs -0 perl -CSD -Mutf8 -0777 -ne '
  while (/confirmationDialog(\((?:[^()]++|(?1))*\))\s*(\{(?:[^{}]++|(?2))*\})\s*message:\s*(\{(?:[^{}]++|(?3))*\})/g) {
    my ($line, $text) = (1 + (substr($_, 0, $-[0]) =~ tr/\n//), $3); my @words = $text =~ /"([^"]*)"/g;
    print "$ARGV:$line\n" if !@words || $text =~ /\\\(/ || grep { length > 80 } @words }')
[ -n "$hits" ] && report "Lange oder zusammengesetzte Rückfrage als schmale Sprechblase. Lösung: .rueckfrage mit einem Knopf „Abbrechen“ (role: .cancel) und höchstens drei kurzen Sätzen benutzen." "$hits"

# Eine Rückfrage braucht einen Weg zurück, meist „Abbrechen“, einmal „Später nochmal“. Ein reiner Hinweis hat genau einen Knopf „OK“.
hits=$(find App -name '*.swift' -print0 | xargs -0 perl -CSD -Mutf8 -0777 -ne '
  while (/\.rueckfrage(?=\()/g) {
    my ($at, $line) = (pos, 1 + (substr($_, 0, $-[0]) =~ tr/\n//));
    pos = $at;
    my $actions = /\G(\((?:[^()]++|(?1))*\))\s*(\{(?:[^{}]++|(?2))*\})/gc ? $2 : ""; pos = $at;
    my $buttons = () = $actions =~ /\bButton\b/g;
    print "$ARGV:$line\n" unless $actions =~ /Button\("(?!OK")[^"]+", role: \.cancel\)/ || $buttons == 1 && $actions =~ /Button\("OK"/ }')
[ -n "$hits" ] && report "Rückfrage ohne Weg zurück. Lösung: Button(\"Abbrechen\", role: .cancel) { … } ergänzen, ein reiner Hinweis bekommt genau einen Knopf „OK“." "$hits"

hits=$(find App -name '*.swift' ! -path App/Kern/Rueckfrage.swift -print0 | xargs -0 perl -CSD -Mutf8 -0777 -ne '
  while (/\.alert(?=\()/g) { my ($at, $line) = (pos, 1 + (substr($_, 0, $-[0]) =~ tr/\n//));
    my $inner = /\G(\((?:[^()]++|(?1))*\))/gc ? $1 : ""; pos = $at;
    print "$ARGV:$line\n" if $inner !~ /^\(now:/ }')
[ -n "$hits" ] && report "Rückfrage mit der Farbe ihrer Umgebung, „Abbrechen“ wäre mal grün, mal weiß. Lösung: .rueckfrage(…) mit denselben Angaben benutzen." "$hits"

# Das fällt sonst erst beim Bau auf dem Mac auf: `swiftc -parse` lässt es durch. Klammerinhalt zählt nicht, darin stehen auch sonst Kommas.
hits=$(grep -rnE '@(ObservationIgnored|State|Binding|Bindable|FocusState|GestureState|ScaledMetric|Environment|AppStorage|SceneStorage|AccessibilityFocusState)\b.*\bvar ' "${src[@]}" --include='*.swift' \
  | sed -E -e 's#//.*##' -e ':a' -e 's/\([^()]*\)|\[[^][]*\]|<[^<>]*>|"[^"]*"//g' -e 'ta' | grep -E '\bvar [^{;]*,')
[ -n "$hits" ] && report "Zwei Werte hinter einem @State, @ObservationIgnored oder ähnlichem, das übersetzt Swift nicht. Lösung: je Wert eine eigene Zeile." "$hits"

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

# Der Wecker und seine Zeit gehen an kein Sprachmodell. Der Umweg über die Schlafenszeit ist mit `followsAlarm` gesperrt und in `-pruefansicht kanarie` getestet.
alarm='[Ww]akeAlarm|Wake[A-Z]|PhoneAlarm|(Phone|Watch)Wake|Wecker(Lage|Datei|Probe)|Wecker\.shared|\.wecker([^A-Za-z]|$)'
hits=$(grep -rnE "$alarm" App/Bereiche/Assistent)
[ -n "$hits" ] && report "Wecker im Assistenten. Lösung: weglassen, er bleibt auf der Wecker- und der Schlafseite." "$hits"
# Der Umweg über den Plan für die Nacht und die Energie danach. Erlaubt sind nur die Antworten, die das iPhone selbst schreibt, und CoachKontext.swift, das nur Freigegebenes kennt.
hits=$(grep -rnE '(^|[^A-Za-z])(tonight|TonightPlan|forecast)([^A-Za-z]|$)' App/Bereiche/Assistent --include='*.swift' | grep -vE '/(RegelCoach|FreieAntwort|CoachKontext)\.swift:')
[ -n "$hits" ] && report "Plan für die Nacht im Assistenten, er folgt dem Wecker. Lösung: weglassen, Sprachmodelle lesen nur ReadContext und CoachValues." "$hits"

# Der Plan kennt nur die Weckzeit, nicht ob der Wecker klingelt. Das weiß allein `WakeDisplay`.
hits=$(grep -rnE 'followsAlarm|(Wecker|[Kk]lingel|[Ww]eckt).*\.wakeTime|\.wakeTime.*(Wecker|[Kk]lingel|[Ww]eckt)' App Watch Widgets WatchWidgets WidgetsGemeinsam WidgetsAnsichten KomplikationAnsichten Packages/LichtstandKit/Sources/LichtstandUI --include='*.swift' \
  | grep -vE '^App/Bereiche/(Assistent/|Wecker/WeckerKanarie\.swift)')
[ -n "$hits" ] && report "Aussage über den Wecker aus dem Schlafplan. Lösung: WakeDisplay.tonight zeigen, das kennt Demo-Modus, Erlaubnis und Ablauf." "$hits"

# „Um 07:00“ ist nach „Ich bin wach“ und vor freien Tagen falsch, der Tag muss dabeistehen. Die bloßen Ziffern sind deshalb überall verboten,
# außer in diesen ganzen Zeilen: große Anzeige in App und Uhr, Titel der Schlafkarte und die Karte „Heute Nacht“, deren Überschrift den Tag nennt.
erlaubt='^(App/Bereiche/Wecker/WeckerView|Watch/Seiten/WeckerPage)\.swift:[0-9]+: *Text\(WakeText\.bareTime\((display\.)?alarm\)\)\.[^"]*$|/Weckanzeige\.swift:[0-9]+: *guard [^"]* else \{ return WakeText\.bareTime\(alarm\) \}$|/Weckanzeige\.swift:[0-9]+: *let time = WakeText\.bareTime\(plan, calendar: calendar\), planned = "Geplant für \\\(time\)\."$'
hits=$(grep -rnE 'bareTime' "${src[@]}" --include='*.swift' | grep -vE "$erlaubt|/Rechnung/Wecker\.swift:|^[^:]*:[0-9]+: *///")
# Kein Umweg über eine andere Uhrzeit: in den Dateien des Weckers gar nicht, sonst nicht zusammen mit „klingelt“ oder „weckt“.
# Ausnahmen: WakeText selbst (Wecker.swift) und die jetzige Uhrzeit, während die Uhr klingelt.
umweg='(Text|Format)\.time\(|String\(format:|\.formatted\(|DateFormatter|style: *\.time\b|\.dateTime\b|\\\([^)]*\.(hour|minute)\b'
hits+=$'\n'$(find "${src[@]}" -name '*Weck*.swift' -print0 | xargs -0 grep -HnE "$umweg" | grep -vE '/WeckerKlingelt\.swift:[0-9]+: *Text\(Format\.time\(now\)\)|/Rechnung/Wecker\.swift:')
hits+=$'\n'$(grep -rnE "([Kk]lingel|[Ww]eckt).*($umweg)|($umweg).*([Kk]lingel|[Ww]eckt )" "${src[@]}" --include='*.swift' | grep -vE '^[^:]*:[0-9]+: *///')
hits=$(sort -u <<<"$hits" | sed '/^$/d')
[ -n "$hits" ] && report "Uhrzeit des Weckers ohne Tag. Lösung: WakeText.inline, moment oder lasting benutzen." "$hits"

# „Heute“ und „morgen“ veralten um Mitternacht. Der Ablauf und der App-Kern erzeugen Texte, die stehen bleiben: dort nur der Wochentag.
# Ansichten rechnen mit der Zeit aus `TimelineView`. Nur `alert` darf mit `Date()` rechnen, sein Text nennt nie „heute“ oder „morgen“ (Test).
hits=$(find App/Kern Watch/Kern "$kit"/Ablauf -name '*Weck*.swift' -print0 | xargs -0 grep -HnE 'WakeText\.(inline|moment|evening|ready|day)\(')
hits+=$'\n'$(find App/Bereiche Watch/Seiten -name '*Weck*.swift' -print0 | xargs -0 grep -HnE '\bnow( = |: *|\()(Date\(\)|(Date)?\.now\b)' | grep -vE '\.alert\(now: (lage\.now\()?Date\(\)\)')
hits=$(sed '/^$/d' <<<"$hits")
[ -n "$hits" ] && report "Text über den Wecker, der nach Mitternacht falsch wird. Lösung: WakeText.lasting oder TimelineView(.everyMinute) benutzen." "$hits"

# Die Sammeltypen und ihre Dateien enthalten jede Datenart, auch ohne dass ihr Name fällt.
guarded "Sammlung aller eigenen Daten" \
  'UserCollections|CollectionFile|userData|zyklus\.json|(^|[^A-Za-z0-9_])(model|m|appModel)\.data([^A-Za-z0-9_.?!]|$)' \
  "Nur die einzelnen Felder benutzen, die wirklich gebraucht werden (model.data.profile)." \
  "$kit"/Daten/{EigeneDaten,Ablage,Dateiablage}.swift Packages/LichtstandKit/Sources/LichtstandAktionen/Aktionen/Fuellung.swift App/Kern/{AppModel,LocalStore,ZyklusStand}.swift \
  App/Bereiche/Zyklus/ZyklusView.swift App/Bereiche/Einstellungen/EinstellungenView.swift App/Kern/Kalender/KalenderEchtprobe.swift

# Der Export enthält die offenen Einträge, deshalb gilt für ihn dasselbe.
guarded "Datenexport" 'UserExport' "Den Export erzeugen nur die Einstellungen." \
  "$kit"/Daten/Ablage.swift App/Bereiche/Einstellungen/{EinstellungenView,DatenExport}.swift

# Was nach außen geht (Aktionen, Export für die eigene KI, Vertrag mit dem Server), kennt nur den eigenen Datentyp aus dem Modul
# LichtstandAktionen. Gefüllt wird er allein in Fuellung.swift. Die Regel greift, sobald es eine der Stellen gibt.
actions=Packages/LichtstandKit/Sources/LichtstandAktionen
outside=()
for path in "$actions" App/Kern/{ActionHost.swift,Server} App/Bereiche/Verbinden App/Bereiche/Assistent/{CoachKontext,Esskorb,FotoAnhang}.swift App/Bereiche/Tagebuch/EssenSchaetzung.swift "$kit"/Daten/Conversation.swift Vertrag; do [ -e "$path" ] && outside+=("$path"); done
hits=$(grep -rnE 'bloodGlucose|systolic|diastolic|bloodPressure' "${outside[@]}")
[ -n "$hits" ] && report "Blutzucker oder Blutdruck an einer Stelle, die nach außen geht. Lösung: weglassen, diese Werte verlassen die App nie." "$hits"
# Dort ist auch jeder Name mit Wecker oder Weckzeit verboten, und der Plan für die Nacht samt Energie danach: Beides folgt dem Wecker.
# Erlaubt ist der Plan nur in Fuellung.swift, das die Uhrzeiten entfernt, in ActionContext.swift, wo sie deshalb fehlen dürfen, und in CoachKontext.swift.
hits=$(grep -rnE "$alarm" "${outside[@]}"; grep -rniE 'alarm|wecker|weckzeit' "${outside[@]}" --include='*.swift' | grep -vE '/(Fuellung|CoachKontext)\.swift:'
  grep -rnE '(^|[^A-Za-z])(tonight|TonightPlan|forecast)([^A-Za-z]|$)' "${outside[@]}" --include='*.swift' | grep -vE '/(Fuellung|ActionContext|CoachKontext)\.swift:')
hits=$(sed '/^$/d' <<<"$hits" | sort -u)
[ -n "$hits" ] && report "Wecker an einer Stelle, die nach außen geht. Lösung: weglassen, die Weckzeit bleibt auf iPhone und Uhr." "$hits"
hits=$(grep -rniE 'weck(er|zeit|ruf|t\b)|\balarm|alarm_|_alarm|klingel|schlummer|snooze|tonight|(heute|kommende|nächste) nacht|wake_?up|forecast' Vertrag)
[ -n "$hits" ] && report "Wecker im Vertrag. Lösung: aus Katalog oder Beispiel entfernen und Scripts/vertrag.sh neu ausführen." "$hits"
hits=$(grep -rnE '(^|[^A-Za-z])(DayRecord|UserProfile|EngineOutput|UserCollections|UserData|UserExport)([^A-Za-z]|$)' "$actions" --include='*.swift' | grep -v '^[^:]*/Fuellung\.swift:')
[ -n "$hits" ] && report "Sammeltyp in den Aktionen. Lösung: das einzelne Feld in ActionContext.swift ergänzen und nur in Fuellung.swift füllen." "$hits"
hits=$(grep -rniE 'zyklus|menstru|periode\b|eisprung|schwanger|verhütung|\b(cycle|ovulation|pregnan)|laborwert|phenoage|blutdruck|blutzucker|glucose|ferritin|cholesterin' Vertrag)
[ -n "$hits" ] && report "Geschützte Daten im Vertrag. Lösung: aus Katalog oder Beispiel entfernen und Scripts/vertrag.sh neu ausführen." "$hits"

# Als „selbst geschrieben“ gilt nur, was aus dem Eingabefeld kommt. Alles andere bereitet die App vor.
hits=$(grep -rnE '"[^"]*\bCoach\b[^"]*"' "${src[@]}" --include='*.swift')
[ -n "$hits" ] && report "„Coach“ in einem Text. Lösung: In der Oberfläche heißt er überall „Assistent“." "$hits"

hits=$(grep -rnE 'CoachQuestion\((typed|fixed|stored):' App --include='*.swift' | grep -vE '^App/Bereiche/Assistent/(AssistentView|CoachGespraech|Kanarie)\.swift:')
[ -n "$hits" ] && report "Vorbereiteter Text als eigene Frage. Lösung: CoachQuestion(about:dated:tags:) benutzen, dann bleiben nicht freigegebene Einträge auf dem iPhone." "$hits"

# Die Aufgabe eines Check-ins geht nur im Lauf hinaus, Karten holt nur der Vorrat: Dort stehen Zustimmung, Beispieldaten und die Grenze je Tag.
hits=$(grep -rnE 'CoachQuestion\(checkIn:' App --include='*.swift' | grep -vE '^App/Bereiche/Assistent/(CheckInLauf|CoachGespraech|Kanarie)\.swift:'
  grep -rnE 'CardServer|CardBrief' App --include='*.swift' | grep -vE '^App/(Kern/Server/Kartenvorrat|Bereiche/Assistent/Kanarie)\.swift:')
[ -n "$hits" ] && report "Check-in oder Karten an der Prüfung vorbei. Lösung: Gespraeche.open(_:_:) oder Kartenvorrat.refresh benutzen." "$hits"
# Mitteilungen stehen auf dem Sperrbildschirm. Name und Text eines Check-ins kommen fertig geprüft aus CheckInNotice.
hits=$(grep -nE 'content\.|shareable|\.task([^A-Za-z(]|$)|checkIn\.title' App/Kern/CheckInMitteilungen.swift | grep -vE ':  *content\.title = notice\.title; content\.body = CheckInNotice\.body; content\.sound = \.default$')
[ -n "$hits" ] && report "Eigener Text in der Mitteilung eines Check-ins. Lösung: nur notice.title und CheckInNotice.body zeigen." "$hits"

# Claude antwortet nur über unseren Server, dessen Adresse aus der Bau-Einstellung kommt. Ins Netz für Claude geht nur ServerClient.swift.
hits=$(grep -rnE 'api\.anthropic\.com|x-api-key|anthropic-version|sk-ant-' "${src[@]}" Vertrag Config --include='*' | grep -v 'https://www.anthropic.com/legal')
[ -n "$hits" ] && report "Direkter Weg zu Anthropic. Lösung: ServerCall benutzen, die App kennt keinen Schlüssel." "$hits"
hits=$(grep -rnE '[a-z0-9]{8,}\.supabase\.(co|in)|sb_(publishable|secret)_|eyJhbGciOi' . --include='*.swift' --include='*.xcconfig' --include='*.plist' --include='*.yml' --include='*.md' --include='*.json' --exclude='Local.xcconfig' --exclude-dir=build --exclude-dir=.build)
[ -n "$hits" ] && report "Adresse oder Schlüssel des Servers im Repo. Lösung: nach Config/Local.xcconfig (SERVER_HOST, SERVER_KEY)." "$hits"
hits=$(grep -rnE 'ServerTransport|URLSession|URLRequest' App/Kern/Server App/Bereiche/Verbinden App/Bereiche/Assistent App/Bereiche/Tagebuch/EssenSchaetzung.swift "$actions" --include='*.swift' | grep -vE '^(App/Kern/Server/(ServerClient|NachgestellterServer)|Packages/LichtstandKit/Sources/LichtstandAktionen/Gespraech/ServerSession)\.swift:')
[ -n "$hits" ] && report "Netzzugriff am Server vorbei. Lösung: über ServerZugang.shared.session, dort wird die Zustimmung geprüft." "$hits"

# Suche im Netz: Gefundenes ist fremder Text. Es steht nur auf seiner Karte und kommt in keine Anfrage, deshalb kennen Gespräch und Verlauf die Typen gar nicht.
guarded "Text aus dem Netz" '(^|[^A-Za-z])Web(Findings|Source|Address|Text)([^A-Za-z]|$)' "Gefundenes bleibt in ResearchCard und erscheint nur in RechercheKarte." \
  "$kit"/Daten/{WebFindings,ResearchCard}.swift "$actions"/Gespraech/ResearchServer.swift App/Bereiche/Assistent/Recherche{Karte,Beispiel}.swift
guarded "Karte zur Suche im Netz" '(^|[^A-Za-z])ResearchCard([^A-Za-z]|$)' "Aus der Karte geht nur die Frage hinaus, über CoachGespraech.search." \
  "$kit"/Daten/{ResearchCard,Conversation}.swift "$actions"/Gespraech/ResearchServer.swift App/Bereiche/Assistent/{Recherche,RechercheKarte,RechercheBeispiel,CoachGespraech,Gespraeche}.swift
guarded "Anfrage an die Suche im Netz" 'ResearchServer\.search|ServerCall\.research|open\(\.research' "CoachGespraech.search benutzen, dort steht auf der Karte, was hinausgeht." \
  "$actions"/Gespraech/ResearchServer.swift App/Bereiche/Assistent/{Recherche,Kanarie}.swift
guarded "Zeilen einer ausgeführten Planänderung" 'shownLines|ranUnasked' "Sie nennen auch geschützte Namen und stehen nur im Verlauf auf diesem iPhone: ActionRunner schreibt sie, Aktionszeile zeigt sie." \
  "$kit"/Daten/ChangeLog.swift "$actions"/Aktionen/ActionRunner.swift App/Bereiche/Assistent/Aktionszeile.swift
hits=$(grep -rnE '\.search\((id|message)' App --include='*.swift' | grep -v '^App/Bereiche/Assistent/RechercheKarte\.swift:[0-9]*: *Button {')
[ -n "$hits" ] && report "Suche im Netz ohne Antippen. Lösung: Nur der Knopf „Suchen“ in RechercheKarte startet sie." "$hits"
hits=$(grep -nE 'Link\(|markdown|AttributedString|LocalizedStringKey|AsyncImage|URL\(string' App/Bereiche/Assistent/RechercheKarte.swift)
[ -n "$hits" ] && report "Fremder Text mit Link, Bild oder Auszeichnung. Lösung: Text.ganz mit fertigem String, geöffnet wird nur WebAddress.url." "$hits"

# Eine Fassung des Vertrags, die ein Server kennt oder die auf main liegt, ändert sich nie mehr. Ohne main (Kopie, erster Klon) entfällt der Vergleich damit.
for item in aktionen.json:contract:ActionCatalog.swift bereiche.json:schema:AreaExport.swift; do
  IFS=: read -r file key place <<<"$item"
  number() { grep -m1 -E "^  \"$key\" : [0-9]+" | tr -dc 0-9; }
  # Diese Fassungen kennt ein Server. Sie gelten auch ohne main und solange dort noch eine andere Nummer liegt.
  case $file:$(number <"Vertrag/$file") in
    aktionen.json:1) known=e228b4e523587779347204b55517d29a101ae3f8 ;; aktionen.json:8) known=34080492dbeb3c0f5fe859354346eb03dabf0f7c ;;
    bereiche.json:1) known=48a3c32e428209badf9e25af3f96820682324adc ;; bereiche.json:2) known=a81f59bf295cde6cb3c25db527ab8aff7b4cf0de ;; *) known= ;;
  esac
  if [ -n "$known" ]; then
    [ "$(git hash-object "Vertrag/$file")" != "$known" ] \
      && report "Vertrag geändert, Nummer nicht. Lösung: \"$key\" in $place erhöhen, dann Scripts/vertrag.sh und die Prüfsumme der neuen Nummer hier eintragen." "Vertrag/$file"
    continue
  fi
  old=$(git -c safe.directory='*' show "origin/main:Vertrag/$file" 2>/dev/null) || continue
  [ "$(number <<<"$old")" = "$(number <"Vertrag/$file")" ] && [ "$old" != "$(<"Vertrag/$file")" ] \
    && report "Vertrag geändert, Nummer nicht. Lösung: \"$key\" in $place erhöhen, dann Scripts/vertrag.sh." "Vertrag/$file"
done

# Swift findet Typnamen nur über die Importe derselben Datei, LichtstandKit reicht Foundation nicht weiter. Das zeigt sonst erst der Bau in Xcode.
# Kommentare und Zeichenketten zählen nicht. Bringt ein weiteres Framework von Apple Foundation mit, kommt es in `bringt`.
hits=$(find . -name '*.swift' -not -path '*/.*' -not -path './build/*' -print0 | xargs -0 awk '
  BEGIN {
    bringt = " Foundation SwiftUI UIKit WatchKit WidgetKit XCTest HealthKit UserNotifications ActivityKit AlarmKit AppIntents AVFoundation WatchConnectivity CoreLocation CoreMotion Vision VisionKit PhotosUI FoundationModels EventKit "
    typen = "Date|DateInterval|DateComponents|DateFormatter|Calendar|TimeZone|TimeInterval|Locale|URL|URLComponents|URLRequest|URLSession|Data|UUID|FileManager|JSONEncoder|JSONDecoder|JSONSerialization|UserDefaults|Bundle|ProcessInfo|NotificationCenter|Decimal|CharacterSet|IndexSet|NumberFormatter|LocalizedError|NSError|NSRegularExpression|NSLock"
  }
  function melde() { if (typ != "" && !ok) print datei ":" zeile ": " typ }
  FNR == 1 { melde(); datei = FILENAME; sub(/^\.\//, "", datei); typ = ""; ok = 0; text = 0; block = 0 }
  {
    s = $0
    # Mehrzeilige Zeichenketten: Nur was davor oder dahinter steht, ist Code.
    n = split(s, stueck, "\"\"\""); s = ""
    for (i = 1; i <= n; i++) { if (i > 1) text = !text; if (!text) s = s " " stueck[i] }
    gsub(/"([^"\\]|\\.)*"/, " ", s)
    if (block) { if (!match(s, /\*\//)) next; s = substr(s, RSTART + 2); block = 0 }
    gsub(/\/\*([^*]|\*+[^*\/])*\*+\//, " ", s)
    sub(/\/\/.*/, "", s)
    if (match(s, /\/\*/)) { s = substr(s, 1, RSTART - 1); block = 1 }
    if (s ~ /^ *(@[A-Za-z_]+(\([a-z]+\))? +)*((public|package|internal|private|fileprivate) +)?import /) {
      sub(/.*import +((struct|class|enum|protocol|func|typealias|var|let) +)?/, "", s); sub(/[^A-Za-z_].*/, "", s)
      if (index(bringt, " " s " ")) ok = 1
    } else if (typ == "" && match(" " s " ", "[^A-Za-z0-9_.](" typen ")[^A-Za-z0-9_]")) { typ = substr(" " s " ", RSTART + 1, RLENGTH - 2); zeile = FNR }
  }
  END { melde() }')
[ -n "$hits" ] && report "Typ aus Foundation ohne Import. Lösung: „import Foundation“ in die genannte Datei schreiben." "$hits"

# `minX`, `maxY`, `CGPoint.zero` und Ähnliches bringt auf dem Mac erst CoreGraphics mit, unter Linux schon Foundation. Der Rechenkern baut hier also und dort nicht.
hits=$(grep -rnE '\bCGRect\b|\.(min|mid|max)[XY]\b|\bCG(Point|Size|Vector)(\.zero\b|\(\))' Packages/LichtstandKit/Sources/{LichtstandKit,LichtstandAktionen} --include='*.swift' || true)
[ -n "$hits" ] && report "Aus CoreGraphics im Rechenkern, das baut nur unter Linux. Lösung: Kanten und Punkte als Double rechnen, Nullwerte als CGPoint(x: 0, y: 0) oder CGSize(width: 0, height: 0) schreiben." "$hits"

# `#expect(round.roll("a"))` übersetzt nicht, wenn `roll` sein Ziel ändert und der Aufruf allein dasteht. Mit `&&` oder `==` dahinter geht es.
# Die Namen kommen aus dem Code, gemeldet wird nur ein `var` aus derselben Datei.
aendernd=$(grep -rhoE 'mutating func [A-Za-z]+' Packages App --include='*.swift' | awk '{ print $3 }' | sort -u | paste -sd'|' -)
hits=$(find Packages/*/Tests -name '*.swift' -print0 | AENDERND="$aendernd" xargs -0 perl -ne '
  push @{ $f{$ARGV} }, [$., $_, $1] while /#(?:expect|require)\((?:try )?([a-z]\w*)(?:\.\w+)*\.(?:$ENV{AENDERND})(\((?:[^()]++|(?2))*\))\s*[,)]/g;
  $var{$ARGV}{$1} = 1 while /\bvar ([a-z]\w*)\b/g;
  close ARGV if eof;
  END { for my $d (sort keys %f) { for (@{ $f{$d} }) { my ($n, $z, $name) = @$_; print "$d:$n: $z" if $var{$d}{$name} } } }')
[ -n "$hits" ] && report "Der Aufruf in #expect ändert sein Ziel, das übersetzt nicht. Lösung: vorher in eine Konstante legen oder eine Funktion im Test darum bauen." "$hits"

# Dasselbe für die Typen aus LichtstandAktionen.
typen=$(grep -rhoE '^public .*(struct|enum|class|actor|protocol|typealias) [A-Z][A-Za-z]+' "$actions" | grep -oE '[A-Za-z]+$' | sort -u | paste -sd'|' -)
hits=$(grep -rLE '^(@[a-z]+ )?import LichtstandAktionen' App --include='*.swift' | tr '\n' '\0' | xargs -0 grep -HnwE "$typen" | grep -vE '^[^:]*:[0-9]+: *//')
[ -n "$hits" ] && report "Typ aus LichtstandAktionen ohne Import. Lösung: „import LichtstandAktionen“ in die genannte Datei schreiben." "$hits"

# Gelöschtes geht nur dann mit keinem alten Gespräch mehr hinaus, wenn die Gespräche von jeder neuen Zeile im Gedächtnis erfahren.
# Das prüft kein Test im Kern, deshalb muss der Aufruf an der einen Stelle stehen, durch die jede Änderung läuft, und kein Weg daran vorbei führen.
body() { awk -v name="$1" 'index($0, "func " name) { on = 1 } on { print } on && /^    }/ { exit }' App/Kern/AppModel.swift | grep -vE '^ *//'; }
grep -q 'Gespraeche\.shared\.know(' <<<"$(body 'update<')" && grep -q 'catchUp(.*memories: data\.memories\.lines' <<<"$(body recoverActions)" \
  || report "Gespräche erfahren nichts von neuen Zeilen im Gedächtnis. Lösung: Gespraeche.shared.know in AppModel.update und catchUp(with:memories:) in recoverActions aufrufen." App/Kern/AppModel.swift
hits=$(grep -rnE '(userData\.change|changeUserData).*[.](memories|editable)' App --include='*.swift')
[ -n "$hits" ] && report "Gedächtnis an AppModel.update vorbei geändert. Lösung: model.update benutzen, sonst erfahren die Gespräche nichts davon." "$hits"

# Der Kalender des iPhones: Nur eine Datei öffnet ihn. Sonst ließe sich an Zustimmung, Beispieldaten und der gespeicherten Kennung vorbei lesen oder löschen.
# `KalenderEchtprobe` gibt es nur im Debug-Bau für den Simulator: Sie prüft diese Datei am echten Kalender.
dienst=App/Kern/Kalender/KalenderDienst.swift probe=App/Kern/Kalender/KalenderEchtprobe.swift
[ -e "$dienst" ] || report "Datei fehlt. Lösung: dienst in Scripts/pruefe.sh anpassen." "$dienst"
[ "$(head -1 "$probe")" = "#if DEBUG" ] && [ "$(tail -1 "$probe")" = "#endif" ] || report "Die Probe am echten Kalender gehört ganz in „#if DEBUG“." "$probe"
hits=$(grep -rnE 'import EventKit|(^|[^A-Za-z])EK[A-Z][A-Za-z]+|EventKitDienst\(' . --include='*.swift' --exclude-dir=build --exclude-dir=.build | sed 's#^\./##' | grep -vE "^$dienst:|^$probe:|^App/Kern/Kalender/KalenderZugang\.swift:[0-9]+: *let dienst = EventKitDienst\(\)$")
[ -n "$hits" ] && report "EventKit außerhalb von $dienst. Lösung: KalenderZugang.shared benutzen, dort werden Zustimmung, Auswahl und Beispieldaten geprüft." "$hits"
# Ort, Teilnehmer, Notizen und Adresse liest die App nie. Notiz und Link gibt es nur an den eigenen Einträgen, in genau zwei Zeilen.
hits=$(grep -nE '\.(location|structuredLocation|attendees|organizer|hasNotes|hasAttendees|notes|url|virtualConference|birthdayContactIdentifier)([^A-Za-z]|$)' "$dienst" \
  | grep -vE '^[0-9]+: *(private static func unit\(_ event: EKEvent\) -> UUID\? \{ PlanEntry\.unit\(link: event\.url\?\.absoluteString, note: event\.notes\) \}|event\.url = URL\(string: entry\.link\); event\.notes = entry\.note)$')
[ -n "$hits" ] && report "Mehr als Beginn, Ende und Titel aus dem Kalender. Lösung: weglassen, die Zustimmung nennt nur das." "$hits"
# Der eigene Kalender wird nur an seiner Kennung erkannt. Der Name dient allein dem Hinweis vor dem Anlegen.
hits=$(grep -rnE '(title|name) *(==|!=)|(==|!=) *(KalenderZugang\.name|Self\.name|"Lichtstand")' App/Kern/Kalender App/Bereiche/Einstellungen/KalenderView.swift "$actions"/Kalender --include='*.swift' --exclude=KalenderEchtprobe.swift \
  | grep -vE '\$0\.title == "iCloud"|var hasNamesake: Bool|isPlain && day == entry\.day && title == entry\.title')
[ -n "$hits" ] && report "Kalender am Namen erkannt. Lösung: PlanCalendar.ownCalendar benutzen, sonst trifft das Löschen einen fremden Kalender." "$hits"
# Was der Kalender „Lichtstand“ bekommt, landet vielleicht in iCloud: nur Pläne, und nie die Beispieldaten.
grep -qE 'let plans = model\.calendarPlans$' App/Kern/Kalender/KalenderZugang.swift && grep -qE 'var calendarPlans: .*isLoaded && !isErasing \? userData\.ownPlans\(planReading\)' App/Kern/AppModel.swift && grep -q 'KalenderZugang\.shared\.dataChanged()' <<<"$(body 'save()')" \
  || report "Der Kalender folgt nicht mehr nur den eigenen Plänen. Lösung: AppModel.calendarPlans benutzen und KalenderZugang.shared.dataChanged() in AppModel.save() aufrufen." App/Kern/AppModel.swift
# Endet die App mitten im Löschen, fände der nächste Start keinen Plan und nähme die Trainings aus dem Kalender.
[ "$(grep -oE 'KalenderZugang\.shared\.forget|store\.erase' <<<"$(body 'eraseAll()')" | head -1)" = KalenderZugang.shared.forget ] \
  || report "Der Kalender erfährt zu spät vom Löschen. Lösung: KalenderZugang.shared.forget() in eraseAll vor store.erase aufrufen." App/Kern/AppModel.swift
# Den Satz im Rechte-Dialog von iOS sieht auch, wer eine App ohne Server hat.
grep -q "Claude" App/Info.plist && report "Claude im Rechte-Dialog. Lösung: neutral schreiben und den Dienst außerhalb des iPhones trotzdem nennen." App/Info.plist
# Ein Bedientest darf nicht davon abhängen, wann der Lauf beginnt: Nachts wäre eine Mahlzeit ein Snack, und um Mitternacht wechselte der Tag.
hits=$(grep -rnE 'launchEnvironment|environment: *\[[":]|\.formatted\(|Calendar\.current' UITests --include='*.swift' | grep -v '^UITests/Hilfen\.swift:')
[ -n "$hits" ] && report "Bedientest nach der Uhr des Rechners. Lösung: Bediener ohne environment starten (dann ist es später Vormittag) oder Bediener.noon, evening, beforeMidnight nehmen, ein Datum schreibt Bediener.written." "$hits"
# Feste Zeiten im Nachgestellten sind eine Wette darauf, wie schnell der Mac bedient. Kurze Takte bis 100 ms sind keine.
hits=$({ grep -nE 'Task\.sleep|timeIntervalSince\(|asyncAfter|Thread\.sleep' App/Kern/Server/Nachgestellt*.swift App/Kern/Kalender/Nachgestellt*.swift App/Bereiche/Assistent/CheckInBeispiel.swift | grep -vE 'Task\.sleep\(for: \.milliseconds\(([0-9]{1,2}|100)\)\)'
  grep -nE '(isHeld|isSlow).*Task\.sleep' App/Kern/AppModel.swift | sed 's#^#App/Kern/AppModel.swift:#'
  grep -rnE 'sleep\(.*(Date\(\)|timeIntervalSince)' UITests --include='*.swift' | grep -v '^UITests/Hilfen\.swift:'; })
[ -n "$hits" ] && report "Feste Dauer im Nachgestellten oder im Test. Lösung: in der App mit Halt.….wait() anhalten, im Test mit Bediener.release(.…) weiterlaufen lassen, Fristen mit „lichtstand.uhr.vor“." "$hits"
# Eine Meldung, die nach Sekunden verschwindet, verpasst ein Test auf einem langsamen Mac.
hits=$(perl -0777 -ne '
  while (/Task\.sleep\(for: \.seconds\((?:[^()\n]*\b(?:[2-9]|\d\d+)|pause\.remaining\(\))\)\)[^\n]*(?:\n[^\n]*){0,2}?\b(?:is[A-Z]\w* = false|\w+ = nil)/g) { my $n = 1 + (substr($_, 0, $-[0]) =~ tr/\n//); print "$ARGV:$n\n" }' $(find App -name '*.swift' ! -name Zuruf.swift))
[ -n "$hits" ] && report "Kurze Meldung mit fester Dauer. Lösung: await Kurzmeldung.wait(.seconds(…)), im Test nach dem Hinsehen Bediener.release(.meldung)." "$hits"
halts() { sed -n '/enum Halt: String/,/^ *}$/p' "$1" | grep -oE '^ *case [a-z, ]+' | sed 's/case//' | tr -d ' ' | tr ',' '\n' | sort; }
[ -n "$(halts App/Kern/Zuruf.swift)" ] && [ "$(halts App/Kern/Zuruf.swift)" = "$(halts UITests/Hilfen.swift)" ] || report "Test und App kennen verschiedene Halte, ein Ruf ginge ins Leere. Lösung: beide Listen „enum Halt“ angleichen." "App/Kern/Zuruf.swift, UITests/Hilfen.swift"
# Ein #require im anderen übersetzt Swift nicht, das zeigt sonst erst der Lauf auf GitHub.
hits=$(find Packages/LichtstandKit/Tests -name '*.swift' -print0 | xargs -0 perl -ne 'while (/#require(\((?:[^()]++|(?1))*\))/g) { if (index($1, "#require") >= 0) { print "$ARGV:$.: $_"; last } } close ARGV if eof')
[ -n "$hits" ] && report "Ein #require im anderen. Lösung: das innere vorher in eine Konstante." "$hits"

# Ein Mac läuft nur für Teile aus der Liste in Scripts/teile.sh, eine vergessene Testklasse liefe nie.
hits=$(Scripts/teile.sh pruefen)
[ -n "$hits" ] && report "Testklassen und Teile passen nicht zusammen. Lösung: in Scripts/teile.sh in ALLE eintragen; läuft die Klasse in einem anderen Teil mit, in ZUSATZ und in Scripts/uitests.sh starten; hat der Teil keine Klasse, in ALLE, OHNE_KLASSE und in uitests.sh einen Zweig." "$hits"
hits=$(Scripts/teile.sh jobs)
[ -n "$hits" ] && report "Mac-Job, der bei jedem Push liefe. Lösung: „needs: kern“ und „if: needs.kern.outputs.liste != '[]'“ (oder die Matrix daraus) ergänzen." "$hits"
hits=$(Scripts/teile-test.sh)
[ $? != 0 ] && report "Scripts/teile.sh wählt falsch. Lösung: Skript oder Beispiele in Scripts/teile-test.sh anpassen." "$hits"

if command -v swiftc >/dev/null; then
  # Einzeln, weil Dateinamen in verschiedenen Targets doppelt vorkommen dürfen.
  out=$(find "${src[@]}" UITests -name '*.swift' -print0 | xargs -0 -n 1 -P 4 swiftc -frontend -parse 2>&1 | grep -E 'error:')
  [ -n "$out" ] && report "Syntaxfehler" "$out"
fi
[ $fail = 0 ] && echo "Alles in Ordnung."
exit $fail
