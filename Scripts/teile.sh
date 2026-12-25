#!/usr/bin/env bash
# Welche Mac-Teile ein CI-Lauf braucht. Die einzige Liste der Teile steht hier.
# Aufruf in der CI: Scripts/teile.sh, Eingaben nur über EREIGNIS, AKTION, LABEL und TEILE. Ausgabe: liste=<Matrix als JSON> und alle=true|false.
# Scripts/teile.sh pruefen [Ordner] [uitests.sh]   nennt Testklassen, die in der Liste fehlen, und Teile, die nichts starten.
# Scripts/teile.sh jobs [Ordner]                   nennt Mac-Jobs in den Workflows, die nicht an „kern“ und der gewählten Liste hängen.
set -uo pipefail
cd "$(dirname "$0")/.."

# Ein Teil heißt wie seine Testklasse ohne „Tests“.
ALLE="Ablauf Bilder Schrift Unterseiten Uebungen Zyklus Labor Aktionen KIServer KIServerKlein Wecker"
# Zusatzklassen laufen in einem anderen Teil mit (Scripts/uitests.sh): ZyklusAblehnen bei Zyklus.
ZUSATZ="ZyklusAblehnen"
# Teile ohne eigene Klasse: KIServerKlein sind die Seiten aus KIServerTests auf dem kleinen iPhone.
OHNE_KLASSE="KIServerKlein"

in_liste() { case " $2 " in *" $1 "*) return 0 ;; esac; return 1; }
fehler() { echo "::error title=Eingabe teile::$1" >&2; exit 1; }

if [ "${1:-}" = pruefen ]; then
  tests=${2:-UITests} bedienen=${3:-Scripts/uitests.sh}
  paare=$(grep -rhE '^[^/]*class +[A-Za-z0-9_]+ *: *[A-Za-z0-9_]+' "$tests" | sed -E 's/.*class +([A-Za-z0-9_]+) *: *([A-Za-z0-9_]+).*/\1 \2/')
  # Testklassen erben von XCTestCase, auch über eine eigene Basisklasse.
  erben="XCTestCase" neu=1
  while [ $neu = 1 ]; do
    neu=0
    while read -r name basis; do
      [ -n "$name" ] && in_liste "$basis" "$erben" && ! in_liste "$name" "$erben" && { erben="$erben $name"; neu=1; }
    done <<<"$paare"
  done
  klassen=""
  for klasse in ${erben#XCTestCase}; do
    # Eine reine Basisklasse heißt nicht auf „Tests“ und hat Erben.
    [ "${klasse%Tests}" = "$klasse" ] && grep -q " $klasse\$" <<<"$paare" && continue
    klassen="$klassen $klasse"
    teil=${klasse%Tests}
    [ "$teil" != "$klasse" ] && in_liste "$teil" "$ALLE $ZUSATZ" || echo "Testklasse ohne Teil: $klasse"
  done
  code=$(grep -vE '^ *#' "$bedienen")
  for teil in $ALLE $ZUSATZ; do
    in_liste "$teil" "$OHNE_KLASSE" || in_liste "${teil}Tests" "$klassen" || echo "Teil ohne Testklasse: $teil"
  done
  # Was keine eigene Klasse oder keinen eigenen Teil hat, muss uitests.sh selbst starten.
  for teil in $OHNE_KLASSE; do
    grep -qF "LichtstandUITests/${teil}Tests)" <<<"$code" || echo "Teil ohne Klasse, für den $bedienen keinen Zweig hat: $teil"
  done
  for teil in $ZUSATZ; do
    grep -qF -- "-only-testing:LichtstandUITests/${teil}Tests" <<<"$code" || echo "Zusatzklasse, die $bedienen nicht startet: $teil"
  done
  exit 0
fi

if [ "${1:-}" = jobs ]; then
  awk '
    function melde() { if (job != "" && mac && !(kern && liste)) print datei ": " job; job = "" }
    FNR == 1 { melde(); datei = FILENAME; injobs = 0 }
    /^ *#/ { next }
    /^[^ ]/ { melde(); injobs = /^jobs:/; next }
    injobs && /^  [A-Za-z0-9_-]+:/ { melde(); job = $1; sub(/:$/, "", job); mac = kern = liste = 0; next }
    /^    runs-on:.*[Mm]ac/ { mac = 1 }
    /^    needs:.*[^A-Za-z0-9_]kern([^A-Za-z0-9_]|$)/ { kern = 1 }
    /needs\.kern\.outputs\.liste/ { liste = 1 }
    END { melde() }' "${2:-.github/workflows}"/*.yml
  exit 0
fi

wahl=""
case "${EREIGNIS:-}" in
  pull_request) [ "${AKTION:-}" = labeled ] && [ "${LABEL:-}" = alle-teile ] && wahl=$ALLE ;;
  workflow_dispatch)
    eingabe=$(tr -d ' \t\r\n' <<<"${TEILE:-}")
    # Leer wäre ein grüner Lauf ohne Mac, etwa aus einer leeren Variable.
    [ -n "$eingabe" ] || fehler "Leer. Für „nur Linux“ [] angeben."
    if [ "$eingabe" = alle ]; then
      wahl=$ALLE
    elif [ "$eingabe" != "[]" ]; then
      muster='^\["[A-Za-z0-9_/]+"(,"[A-Za-z0-9_/]+")*\]$'
      [[ $eingabe =~ $muster ]] || fehler "Erwartet alle, [] oder eine JSON-Liste wie [\"Ablauf\", \"KIServer/testAbbrechen\"]."
      wahl=$(tr -d '["]' <<<"$eingabe" | tr ',' ' ')
    fi ;;
esac

liste="" gewaehlt=""
for eintrag in $wahl; do
  in_liste "$eintrag" "$gewaehlt" && continue
  gewaehlt="$gewaehlt $eintrag"
  klasse=${eintrag%%/*}
  if [ "$klasse" = "$eintrag" ]; then
    in_liste "$eintrag" "$ALLE" || fehler "Unbekannter Teil. Erlaubt: $ALLE, je auch als Teil/testName."
    auswahl="LichtstandUITests/${klasse}Tests"
  else
    test=${eintrag#*/}
    in_liste "$klasse" "$ALLE $ZUSATZ" && ! in_liste "$klasse" "$OHNE_KLASSE" || fehler "Einzelne Tests gehen nur als Testklasse/testName, KIServerKlein als KIServer/testName."
    # Einen unbekannten Test überginge xcodebuild, der Lauf wäre grün, ohne etwas zu prüfen.
    [[ $test =~ ^test[A-Za-z0-9_]*$ ]] && awk -v klasse="${klasse}Tests" -v test="$test" '
        /^[^\/]*(class|extension) +[A-Za-z0-9_]+/ { drin = $0 ~ ("(class|extension) +" klasse "([^A-Za-z0-9_]|$)") }
        drin && $0 ~ ("^ *func +" test "\\(\\)") { gefunden = 1 }
        END { exit !gefunden }' UITests/*.swift || fehler "Diesen Test gibt es in ${klasse}Tests nicht."
    auswahl="LichtstandUITests/${klasse}Tests/$test"
  fi
  # „name“ steht in den Artefaktnamen, dort sind Schrägstriche verboten.
  liste="$liste${liste:+,}{\"teil\":\"$eintrag\",\"klasse\":\"$klasse\",\"name\":\"${eintrag/\//-}\",\"auswahl\":\"$auswahl\"}"
done

alle=true
for teil in $ALLE; do in_liste "$teil" "$gewaehlt" || alle=false; done
echo "liste=[$liste]"
echo "alle=$alle"
