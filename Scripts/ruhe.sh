#!/usr/bin/env bash
# Kam die App in einem Bedientest nicht zur Ruhe, macht XCTest nach 60 Sekunden einfach weiter und bleibt grün. Hier wird das sichtbar.
# Nur eine Warnung, solange die Ursache offen ist: Es passiert selten und zufällig. Danach soll der Lauf davon rot werden.
# Aufruf: Scripts/ruhe.sh <uitests.log>
awk '/Test Case .* started/ { test = $0; sub(/^.*Tests\./, "", test); sub(/\].*/, "", test) }
  /App animations complete notification not received/ { if (!count[test]++) order[++n] = test }
  /t = .*UNRUHE bei / { what = $0; sub(/^.*UNRUHE bei /, "", what); moving[test] = moving[test] " Dabei lief bei " what "." }
  END { for (i = 1; i <= n; i++) printf "::warning title=App kam nicht zur Ruhe::%s: %d-mal 60 Sekunden ohne Ruhe. Im Protokoll (uitests.log) den Schritt davor ansehen: Welche Animation läuft dort ohne Ende, und wirken Tipps noch?%s\n", order[i], count[order[i]], moving[order[i]] }' "${1:?Protokoll fehlt}"
