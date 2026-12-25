#!/usr/bin/env bash
# Schreibt Vertrag/ neu: was App und Server voneinander wissen. Danach die Änderung ansehen. Ändert sich der Katalog, in
# ActionCatalog.swift die Nummer `contract` erhöhen. Ohne dieses Skript vergleicht der Test `vertragIstGleichDemCode` nur.
set -euo pipefail
cd "$(dirname "$0")/.."
VERTRAG_SCHREIBEN=1 swift test --package-path Packages/LichtstandKit "$@" --filter 'vertragIstGleichDemCode|bereichsbeispiele'
