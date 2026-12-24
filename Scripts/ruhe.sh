#!/usr/bin/env bash
# Kam die App in einem Bedientest nicht zur Ruhe, macht XCTest nach 60 Sekunden einfach weiter und bleibt grün. Hier wird das rot.
# Aufruf: Scripts/ruhe.sh <uitests.log>
found=$(awk '/Test Case .* started/ { test = $0; sub(/^.*Tests\./, "", test); sub(/\].*/, "", test) }
  /App animations complete notification not received/ { sub(/^ */, ""); print "  " test ": " $0 }' "${1:?Protokoll fehlt}") || exit 2
[ -z "$found" ] && exit 0
echo "error: Eine Animation endet nicht, solange nimmt die App womöglich keine Tipps an. Lösung: im Protokoll den Schritt davor ansehen und dort die Animation entfernen, die kein Ziel oder kein Ende hat (im Gespräch: ChatScroll.move). Nicht einfach neu starten."
echo "$found"
exit 1
