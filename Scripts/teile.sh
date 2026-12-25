#!/usr/bin/env bash
# Welche Mac-Teile ein CI-Lauf braucht. Die einzige Liste der Teile steht hier.
# Aufruf in der CI: Scripts/teile.sh, Eingaben nur über EREIGNIS, AKTION, LABEL und TEILE. Ausgabe: liste=<Matrix als JSON> und alle=true|false.
# Scripts/teile.sh pruefen [Ordner]   nennt Testklassen, die in der Liste fehlen, und Teile ohne Testklasse.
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
  tests=${2:-UITests}
  klassen=$(grep -rhE '^[^/]*class +[A-Za-z0-9_]+ *: *XCTestCase' "$tests" | sed -E 's/.*class +([A-Za-z0-9_]+).*/\1/')
  for klasse in $klassen; do
    teil=${klasse%Tests}
    [ "$teil" != "$klasse" ] && in_liste "$teil" "$ALLE $ZUSATZ" || echo "Testklasse ohne Teil: $klasse"
  done
  for teil in $ALLE $ZUSATZ; do
    in_liste "$teil" "$OHNE_KLASSE" || grep -qx "${teil}Tests" <<<"$klassen" || echo "Teil ohne Testklasse: $teil"
  done
  exit 0
fi

wahl=""
case "${EREIGNIS:-}" in
  pull_request) [ "${AKTION:-}" = labeled ] && [ "${LABEL:-}" = alle-teile ] && wahl=$ALLE ;;
  workflow_dispatch)
    eingabe=$(tr -d ' \t\r\n' <<<"${TEILE:-}")
    if [ "$eingabe" = alle ]; then
      wahl=$ALLE
    elif [ -n "$eingabe" ] && [ "$eingabe" != "[]" ]; then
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
