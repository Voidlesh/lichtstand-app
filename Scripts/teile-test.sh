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
alle="Ablauf Bilder Schrift Unterseiten Uebungen Zyklus Labor Aktionen KIServer KIServerKlein Wecker"

fall push "" "" "" "|false"
fall pull_request opened "" "" "|false"
fall pull_request synchronize "" "" "|false"
fall pull_request reopened "" "" "|false"
fall pull_request labeled alle-teile "" "$alle|true"
fall pull_request labeled bug "" "|false"
fall pull_request synchronize alle-teile "" "|false"
fall pull_request opened "" alle "|false"
fall workflow_dispatch "" "" "" "|false"
fall workflow_dispatch "" "" "[]" "|false"
fall workflow_dispatch "" "" " [ ] " "|false"
fall workflow_dispatch "" "" alle "$alle|true"
fall workflow_dispatch "" "" "[\"${alle// /\",\"}\"]" "$alle|true"
fall workflow_dispatch "" "" '["Ablauf", "Wecker"]' "Ablauf Wecker|false"
fall workflow_dispatch "" "" '["Ablauf","Ablauf"]' "Ablauf|false"
fall workflow_dispatch "" "" '["KIServer/testAbbrechen"]' "KIServer/testAbbrechen|false"
fall workflow_dispatch "" "" '["ZyklusAblehnen/testDialogAbgelehnt"]' "ZyklusAblehnen/testDialogAbgelehnt|false"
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
exit $fail
