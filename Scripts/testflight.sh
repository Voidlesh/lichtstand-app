#!/usr/bin/env bash
# Baut das Archiv für TestFlight, prüft es und lädt es hoch. Läuft nur auf einem Mac mit Xcode 26 oder neuer.
# Aufruf: Scripts/testflight.sh archiv      baut build/Lichtstand.xcarchive und prüft es, braucht kein Apple-Konto
#         Scripts/testflight.sh hochladen   signiert dieses Archiv bei Apple und schickt es zu App Store Connect
# Umgebung: APPLE_TEAM_ID, BUNDLE_PREFIX, BUILD_NUMBER; zum Hochladen auch ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 (Inhalt der .p8-Datei)
set -euo pipefail
cd "$(dirname "$0")/.."
archive=build/Lichtstand.xcarchive
prefix=${BUNDLE_PREFIX:-de.voidlesh}; number=${BUILD_NUMBER:-1}; team=${APPLE_TEAM_ID:-0000000000}
mkdir -p build

# Das Repo ist öffentlich, also auch das Protokoll: nur Fehlerzeilen zeigen, ohne Namen des Teams und ohne Adressen.
fehler() { python3 - "$1" <<'PY'
import re, sys
lines = []
for line in open(sys.argv[1], encoding='utf-8', errors='replace'):
    if not re.search(r'error[: ]|\*\* .* \*\*', line, re.I): continue
    line = re.sub(r'((?:Apple|iPhone) (?:Distribution|Development|Developer)): .*?\([A-Z0-9]{10}\)', r'\1: …', line)
    line = re.sub(r'(team|account|provider)( named)? ["“\'‘].*?["”\'’](?!\w)', r'\1 „…“', line, flags=re.I)
    line = re.sub(r'[\w.%+-]+@[\w.-]+', '…', line).strip()
    if line not in lines: lines.append(line)
print('\n'.join(lines[:80]))
PY
}

archiv() {
  rm -rf "$archive"
  # Lokale Signatur ohne Zertifikat („-“). Sie trägt die Berechtigungen (Health, App Group) ins Archiv, die echte Signatur kommt
  # beim Hochladen von Apple. CODE_SIGNING_ALLOWED=NO geht nicht: Dann fehlen die Berechtigungen ohne Fehlermeldung.
  xcodebuild archive -project Lichtstand.xcodeproj -scheme Lichtstand -configuration Release -destination 'generic/platform=iOS' \
    -archivePath "$archive" -derivedDataPath build/archiv COMPILER_INDEX_STORE_ENABLE=NO \
    CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY=- AD_HOC_CODE_SIGNING_ALLOWED=YES \
    DEVELOPMENT_TEAM="$team" BUNDLE_PREFIX="$prefix" CURRENT_PROJECT_VERSION="$number" > build/archiv.log 2>&1 \
    || { echo "FEHLER: Archiv nicht gebaut."; fehler build/archiv.log; exit 1; }
  python3 Scripts/archiv_pruefen.py "$archive" "$prefix" "$number"
}

hochladen() {
  missing=""
  for name in APPLE_TEAM_ID ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_P8; do [ -n "${!name:-}" ] || missing+=" $name"; done
  [ -z "$missing" ] || { echo "FEHLER: Es fehlt$missing. Lösung: docs/TESTFLIGHT.md, Schritt 4."; exit 1; }
  [ -d "$archive" ] || { echo "FEHLER: Kein Archiv. Lösung: zuerst Scripts/testflight.sh archiv."; exit 1; }
  secret=$(mktemp -d); trap 'rm -rf "$secret"' EXIT
  (umask 077; printf '%s\n' "$ASC_KEY_P8" > "$secret/key.p8")
  openssl pkey -in "$secret/key.p8" -noout 2>/dev/null || { echo "FEHLER: ASC_KEY_P8 ist kein Schlüssel. Lösung: den ganzen Inhalt der .p8-Datei eintragen, mit der ersten und letzten Zeile."; exit 1; }
  cat > "$secret/optionen.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>signingStyle</key><string>automatic</string>
  <key>teamID</key><string>$APPLE_TEAM_ID</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>uploadSymbols</key><true/>
</dict></plist>
PLIST
  xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$secret/optionen.plist" -exportPath build/hochgeladen \
    -allowProvisioningUpdates -authenticationKeyPath "$secret/key.p8" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID" > build/hochladen.log 2>&1 \
    || { echo "FEHLER: Nicht hochgeladen. Häufige Ursachen stehen in docs/TESTFLIGHT.md."; fehler build/hochladen.log; exit 1; }
  echo "Hochgeladen: Build $number. App Store Connect verarbeitet ihn jetzt, danach erscheint er in TestFlight."
}

case ${1:-} in
  archiv) archiv ;;
  hochladen) hochladen ;;
  *) sed -n '2,5s/^# //p' "$0"; exit 2 ;;
esac
