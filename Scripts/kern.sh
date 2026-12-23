#!/usr/bin/env bash
# Testet den Rechenkern und meldet Ausdrücke, an denen der Typprüfer von Xcode scheitern kann.
set -uo pipefail
cd "$(dirname "$0")/.."
log=$(mktemp)
swift test --package-path Packages/LichtstandKit "$@" -Xswiftc -Xfrontend -Xswiftc -warn-long-expression-type-checking=400 2>&1 | tee "$log" | grep -vE '^\[[0-9]+/[0-9]+\]'
result=${PIPESTATUS[0]}
slow=$(grep -E '^/.*/Sources/.*expression took' "$log" | sort -u)
[ -n "$slow" ] && { echo "FEHLER: Ausdruck zu komplex. Lösung: in Teilausdrücke mit Typangabe zerlegen."; echo "$slow"; result=1; }
exit "$result"
