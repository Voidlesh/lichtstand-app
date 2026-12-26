#!/usr/bin/env bash
# Baut die Probe ohne Xcode-Projekt und startet sie im Simulator.
set -uo pipefail
mkdir -p bilder bau/Probe.app; ui=Packages/LichtstandKit/Sources/LichtstandUI kit=Packages/LichtstandKit/Sources/LichtstandKit/Daten
for f in "$ui/Umbruchwache.swift" "$ui/Schriftgrad.swift"; do
  sed -e '/^import LichtstandKit$/d' -e 's/Color\.clear\.frame(width: 1, height: 1)\.accessibilityElement().*umbruch-gekuerzt.*$/Color.clear.onAppear { print("P| WACHE gekuerzt") }/' -e 's/public static let language: /nonisolated(unsafe) public static var language: /' \
      -e 's/Color\.clear\.accessibilityElement()\(.*\)accessibilityLabel(\(.*\))$/Color.clear.onAppear { print("P| WACHE " + (\2)) }.onDisappear { print("P| WACHE weg") }/' \
      -e 's/^ *\.accessibilityLabel("Text wird.*$/.onAppear { print("P| WACHE Silbentrennung") }/' "$f" > "bau/$(basename "$f")"
done
sed -e '/^import Lichtstand/d' Probe/Durchschnittsmarke.txt > bau/Durchschnittsmarke.swift
grep -n 'WACHE' bau/Umbruchwache.swift
xcrun -sdk iphonesimulator swiftc -target arm64-apple-ios26.0-simulator -swift-version 5 -parse-as-library -O -DDEBUG -module-name Probe \
  Probe/Probe.swift bau/Umbruchwache.swift bau/Schriftgrad.swift bau/Durchschnittsmarke.swift "$ui/ZeichenReihe.swift" Packages/LichtstandKit/Sources/LichtstandKit/Rechnung/Diagrammplatz.swift "$kit/Zeilenumbruch.swift" "$kit/Trennstellen.swift" -o bau/Probe.app/Probe || exit 1
cat > bau/Probe.app/Info.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>probe.trennung</string><key>CFBundleExecutable</key><string>Probe</string><key>CFBundleName</key><string>Probe</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleVersion</key><string>1</string><key>CFBundleShortVersionString</key><string>1</string><key>MinimumOSVersion</key><string>26.0</string>
<key>CFBundleDevelopmentRegion</key><string>de</string><key>UIDeviceFamily</key><array><integer>1</integer></array><key>UILaunchScreen</key><dict/></dict></plist>
P
codesign -s - --force bau/Probe.app
id=$(xcrun simctl list devices available | grep -E 'iPhone' | head -1 | grep -oE '[0-9A-F-]{36}'); xcrun simctl list devices available | grep "$id"
xcrun simctl boot "$id"; xcrun simctl bootstatus "$id" -b > /dev/null; xcrun simctl install "$id" bau/Probe.app || exit 1
zeig() { # Name Argumente…
  local name=$1; shift; echo "== $name: $*"
  [ -n "${lauf:-}" ] && kill "$lauf" 2>/dev/null
  xcrun simctl launch --terminate-running-process --console-pty "$id" probe.trennung "$@" > "/tmp/$name.txt" 2>&1 & lauf=$!
  sleep 6; xcrun simctl io "$id" screenshot "bilder/$name.png" > /dev/null 2>&1; }
IFS=',' read -ra wahl <<< "sl"
xcrun simctl ui "$id" content_size large
for s in "${wahl[@]}"; do
  zeig "echt-$s-1normal" -modus echt -umbruch
  xcrun simctl ui "$id" content_size accessibility-extra-extra-extra-large; sleep 4; xcrun simctl io "$id" screenshot "bilder/echt-$s-2gross.png" > /dev/null 2>&1
  xcrun simctl ui "$id" content_size large; sleep 4; xcrun simctl io "$id" screenshot "bilder/echt-$s-3wieder-normal.png" > /dev/null 2>&1
  grep 'P|' "/tmp/echt-$s-1normal.txt"
done
zeig gegenprobe-zeichen -modus echt -umbruch -trennzeichen; grep 'P|' /tmp/gegenprobe-zeichen.txt
zeig gegenprobe-aus -modus echt -umbruch -silbentrennung; grep 'P|' /tmp/gegenprobe-aus.txt
zeig bild-gross -modus bild -gross -weise weich -sprachen sl
xcrun simctl ui "$id" content_size accessibility-extra-extra-extra-large
zeig zutat-alt -modus zutat -umbruch; grep 'P|' /tmp/zutat-alt.txt; zeig zutat-neu -modus zutat -neu -umbruch; grep 'P|' /tmp/zutat-neu.txt
xcrun simctl ui "$id" content_size large
zeig bausteine -modus bausteine; grep 'P|' /tmp/bausteine.txt
echo "== Tabelle"
xcrun simctl launch --terminate-running-process --console-pty "$id" probe.trennung -modus tabelle -sprachen en,sl & lauf=$!
for _ in $(seq 420); do kill -0 $lauf 2>/dev/null || break; sleep 1; done; kill $lauf 2>/dev/null
cat /tmp/err.txt | head -5; exit 0
