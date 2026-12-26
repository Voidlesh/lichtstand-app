#!/usr/bin/env bash
# Kam ein Tipp in einem Bedientest nicht an, tippt `Bediener.tap(_:until:)` genau einmal nach. Hier wird das am Lauf sichtbar, damit es keinen Fehler der App verdeckt.
# Mehr als zwei je Teil machen ihn rot. Aufruf: Scripts/tipps.sh <uitests.log>
awk '/Test Case .* started/ { test = $0; sub(/^.*Tests /, "", test); sub(/\].*/, "", test) }
  /t = .*NACHGETIPPT / { what = $0; sub(/^.*NACHGETIPPT /, "", what); n++
    printf "::warning title=Tipp kam nicht an::%s: %s. Das Bild zeigt die Seite davor: Lag dort eine Animation, ein Blatt oder eine Fläche ohne allowsHitTesting(false)?\n", test, what }
  /t = .*UNRUHE nach verlorenem Tipp/ { what = $0; sub(/^.*UNRUHE nach verlorenem Tipp: /, "", what)
    printf "::notice title=Bewegung beim verlorenen Tipp::%s: %s\n", test, what }
  END { if (n > 2) { printf "::error title=Zu viele Tipps kamen nicht an::%d in diesem Teil, erlaubt sind zwei. Das ist kein Zufall mehr, die Ursache liegt vermutlich in der App.\n", n; exit 1 } }' "${1:?Protokoll fehlt}"
