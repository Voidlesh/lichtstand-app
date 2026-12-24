#!/usr/bin/env bash
# Nennt die Tests, die nur scheiterten, weil der Simulator die App nicht starten konnte, je Zeile einen für `-only-testing:`.
# Nennt nichts, sobald in dem Durchgang irgendetwas anderes schiefging: Fehler der App werden nie wiederholt.
# Aufruf: Scripts/startfehler.sh <Protokoll eines einzelnen xcodebuild-Durchgangs>
awk '
  /Restarting after unexpected exit|Lost connection to the application|[Cc]rashed/ { other = 1 }
  /error: -\[/ {
    test = $0; sub(/^.*error: -\[/, "", test); text = test; sub(/\].*$/, "", test); sub(/^[^]]*\] : /, "", text)
    # „<unknown>:0“: gemeldet vom System, nicht von einer Prüfung im Test. Der Rest muss ein abgelaufenes Zeitlimit beim Start sein.
    if ($0 ~ /^<unknown>:0: / && text ~ /^Failed to (get background assertion|get launch progress|launch) .*Timed out/) start[test] = 1
    else other = 1
    next
  }
  /error: / { other = 1 }
  /^Test Case .* started\.?/ { open++ }
  /^Test Case .* (passed|failed|skipped) \(/ { open-- }
  /Executed [0-9]+ tests?,/ { complete = 1 }
  /^Test Case .* failed \(/ { test = $0; sub(/^.*-\[/, "", test); sub(/\].*$/, "", test); failed[++n] = test }
  END {
    # Abgebrochen: Tests ohne Ergebnis liefen nie, eine Wiederholung nur der gescheiterten machte den Teil fälschlich grün.
    if (open != 0 || !complete) other = 1
    for (i = 1; i <= n; i++) if (!(failed[i] in start)) other = 1
    if (!other) for (i = 1; i <= n; i++) { gsub(/[. ]/, "/", failed[i]); print failed[i] }
  }' "${1:?Protokoll fehlt}"
