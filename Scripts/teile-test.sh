#!/usr/bin/env bash
# Beispiele für Scripts/teile.sh, je Ereignis. Läuft ohne GitHub, Scripts/pruefe.sh ruft es auf.
set -uo pipefail
cd "$(dirname "$0")/.."
fail=0

# Aufruf: fall <Ereignis> <Aktion> <Label> <teile> <erwartet: „Teile|alle“ oder „Fehler“>
fall() {
  local out got
  if out=$(EREIGNIS=$1 AKTION=$2 LABEL=$3 TEILE=$4 Scripts/teile.sh 2>/dev/null); then
    got="$(grep '^liste=' <<<"$out" | grep -o '"teil":"[^"]*"' | cut -d'"' -f4 | tr '\n' ' ' | sed 's/ $//')|$(sed -n 's/^alle=//p' <<<"$out")"
  else got=Fehler; fi
  [ "$got" = "$5" ] || { echo "Ereignis '$1' '$2' '$3' teile='$4': erwartet '$5', bekommen '$got'"; fail=1; }
}
alle=$(sed -n 's/^ALLE="\(.*\)"$/\1/p' Scripts/teile.sh)
[ -n "$alle" ] || { echo "ALLE in Scripts/teile.sh nicht gefunden"; exit 1; }

fall push "" "" "" "|false"
fall pull_request opened "" "" "|false"
fall pull_request synchronize "" "" "|false"
fall pull_request reopened "" "" "|false"
fall pull_request labeled alle-teile "" "$alle|true"
fall pull_request labeled bug "" "|false"
fall pull_request synchronize alle-teile "" "|false"
fall pull_request opened "" alle "|false"
fall workflow_dispatch "" "" "" Fehler
fall workflow_dispatch "" "" "[]" "|false"
fall workflow_dispatch "" "" " [ ] " "|false"
fall workflow_dispatch "" "" alle "$alle|true"
fall workflow_dispatch "" "" "[\"${alle// /\",\"}\"]" "$alle|true"
fall workflow_dispatch "" "" '["Ablauf", "Wecker"]' "Ablauf Wecker|false"
fall workflow_dispatch "" "" '["Ablauf","Ablauf"]' "Ablauf|false"
fall workflow_dispatch "" "" '["KIServer/testAbbrechen"]' "KIServer/testAbbrechen|false"
fall workflow_dispatch "" "" '["ZyklusAblehnen/testDialogAbgelehnt"]' "ZyklusAblehnen/testDialogAbgelehnt|false"
fall workflow_dispatch "" "" '["KalenderEcht/testAmEchtenKalender"]' "KalenderEcht/testAmEchtenKalender|false"
fall workflow_dispatch "" "" '["Gibtsnicht"]' Fehler
fall workflow_dispatch "" "" '["ZyklusAblehnen"]' Fehler
fall workflow_dispatch "" "" '["KIServer/testGibtsNicht"]' Fehler
fall workflow_dispatch "" "" '["Ablauf/testAbbrechen"]' Fehler
fall workflow_dispatch "" "" '["KIServerKlein/testKarten"]' Fehler
fall workflow_dispatch "" "" '["Ablauf/testMahlzeitEintragen/x"]' Fehler
fall workflow_dispatch "" "" 'Ablauf' Fehler
fall workflow_dispatch "" "" '["Ablauf"];echo x' Fehler
fall workflow_dispatch "" "" '["$(id)"]' Fehler

# Ein einzelner Test: Auswahl für xcodebuild und Artefaktname ohne Schrägstrich.
got=$(EREIGNIS=workflow_dispatch TEILE='["KIServer/testAbbrechen"]' Scripts/teile.sh)
want='liste=[{"teil":"KIServer/testAbbrechen","klasse":"KIServer","name":"KIServer-testAbbrechen","auswahl":"LichtstandUITests/KIServerTests/testAbbrechen"}]'
[ "$(head -1 <<<"$got")" = "$want" ] || { echo "Matrix für einen Test falsch: $got"; fail=1; }

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
# Aufruf: gleich <Fall> <bekommen> <erwartet>
gleich() { [ "$2" = "$3" ] || { echo "$1: erwartet '$3', bekommen '$2'"; fail=1; }; }

# Testklassen und uitests.sh
mkdir "$tmp/t"; cp UITests/*.swift "$tmp/t/"
gleich "heutiger Stand" "$(Scripts/teile.sh pruefen)" ""
: >"$tmp/leer.sh"
got=$(Scripts/teile.sh pruefen UITests "$tmp/leer.sh")
gleich "uitests.sh ohne Zweige" "$got" "Teil ohne Klasse, für den $tmp/leer.sh keinen Zweig hat: KIServerKlein
Teil ohne Klasse, für den $tmp/leer.sh keinen Zweig hat: EigeneKIKlein
Teil ohne Klasse, für den $tmp/leer.sh keinen Zweig hat: KalenderKlein
Teil ohne Klasse, für den $tmp/leer.sh keinen Zweig hat: RechercheKlein
Zusatzklasse, die $tmp/leer.sh nicht startet: ZyklusAblehnen
Zusatzklasse, die $tmp/leer.sh nicht startet: KalenderEcht"
printf 'class Basis: XCTestCase {}\nfinal class NeuTests: Basis {}\n' >"$tmp/t/Neu.swift"
gleich "Klasse mit eigener Basis" "$(Scripts/teile.sh pruefen "$tmp/t")" "Testklasse ohne Teil: NeuTests"
{ cat Scripts/uitests.sh; echo '  LichtstandUITests/ZweigOhneTeilTests) ;;'; } >"$tmp/zweig.sh"
gleich "Zweig ohne Teil" "$(Scripts/teile.sh pruefen UITests "$tmp/zweig.sh")" "Teil, den $tmp/zweig.sh kennt, der aber nicht in ALLE steht: ZweigOhneTeil"

# Mac-Jobs in den Workflows
mkdir "$tmp/w"
cat >"$tmp/w/x.yml" <<'YML'
on:
  pull_request:
jobs:
  gut:
    needs: [kern]
    if: needs.kern.outputs.liste != '[]'
    runs-on: macos-26
  linux:
    runs-on: ubuntu-latest
  archiv:
    name: Archiv für TestFlight (macOS)
    runs-on: ${{ inputs.mac || 'macos-26' }}
    steps: [{ run: Scripts/testflight.sh archiv }]
YML
# Aufruf: auslöser <Datei> <on-Teil>, je ein Mac-Job ohne kern
ausloeser() { printf '%b\njobs:\n  mac:\n    runs-on: macos-26\n' "$2" >"$tmp/w/$1"; }
ausloeser a.yml 'on: push'
ausloeser b.yaml 'on: [workflow_dispatch, pull_request]'
ausloeser c.yml 'on:\n  schedule:\n    - cron: "0 3 * * *"'
ausloeser hand.yml 'on:\n  workflow_dispatch:\n    inputs:\n      push: { type: boolean }'
ausloeser ruf.yml 'on: { workflow_call: {} }'
gleich "Mac-Jobs ohne kern" "$(Scripts/teile.sh jobs "$tmp/w" | sed "s#$tmp/w/##" | sort | tr '\n' ' ')" "a.yml: mac b.yaml: mac c.yml: mac x.yml: archiv "

# Der Commit-Status: das Skript aus ci.yml, mit nachgestelltem gh.
awk '/# <<< stand/{f=0} f{sub(/^          /,""); print} /# >>> stand/{f=1}' .github/workflows/ci.yml >"$tmp/stand.sh"
[ -s "$tmp/stand.sh" ] || { echo "Skript „stand“ in ci.yml nicht gefunden"; fail=1; }
printf '#!/bin/sh\ncase "$2" in */commits/*) echo "$SCHON" ;; *) echo "$2 $4" >>"$GESETZT" ;; esac\n' >"$tmp/gh"; chmod +x "$tmp/gh"
# Aufruf: stand <alle> <Ergebnis der Mac-Teile> <Zahl vorhandener Status> <erwartet, leer = nichts gesetzt>
stand() {
  : >"$tmp/gesetzt"
  PATH="$tmp:$PATH" GESETZT="$tmp/gesetzt" SCHON=$3 ALLE=$1 ERGEBNIS=$2 REPO=o/r SHA=abc LAUF=x sh "$tmp/stand.sh" || { echo "stand $*: Fehler"; fail=1; }
  gleich "stand alle=$1 ergebnis=$2 vorhanden=$3" "$(cat "$tmp/gesetzt")" "$4"
}
stand false skipped 0 "repos/o/r/statuses/abc state=pending"
stand false skipped 1 ""
stand true success 0 "repos/o/r/statuses/abc state=success"
stand true success 1 "repos/o/r/statuses/abc state=success"
stand true failure 1 "repos/o/r/statuses/abc state=failure"
stand true skipped 0 "repos/o/r/statuses/abc state=failure"
stand true cancelled 0 "repos/o/r/statuses/abc state=failure"
exit $fail
