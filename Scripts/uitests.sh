#!/usr/bin/env bash
# Bedient die App im iPhone-Simulator und holt die Bilder aus dem Testergebnis. Aufruf: Scripts/uitests.sh <DerivedData> <Zielordner> [Testklasse, z. B. LichtstandUITests/AblaufTests]
set -uo pipefail
data=$1; out=$2; only=${3:+-only-testing:$3}; mkdir -p "$out"
phone=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=[(x['name'],x['udid']) for r,l in json.load(sys.stdin)['devices'].items() if 'iOS' in r for x in l]
import os
small=os.environ.get('KLEIN')
for want in (('iPhone SE (3rd generation)','iPhone 16e','iPhone 17e') if small else ('iPhone 17 Pro','iPhone 17','iPhone 16 Pro')):
    for name,udid in reversed(d):
        if name==want: print(udid); raise SystemExit
raise SystemExit('Kein iPhone-Simulator')") || exit 1
xcrun simctl boot "$phone"; xcrun simctl bootstatus "$phone" -b >/dev/null
xcrun simctl status_bar "$phone" override --time 9:41 --batteryState charged --batteryLevel 100
rm -rf ergebnis.xcresult roh
xcodebuild test-without-building -xctestrun "$(ls "$data"/Build/Products/*.xctestrun | head -1)" -destination "id=$phone" \
  $only -resultBundlePath ergebnis.xcresult > uitests.log 2>&1
result=$?
grep -E "Test Case .*(passed|failed)|: error:" uitests.log | sed -E 's/^.*(UITests\/)/\1/' | sort -u
xcrun xcresulttool export attachments --path ergebnis.xcresult --output-path roh >/dev/null && python3 - "$out" <<'PY'
import json, os, re, shutil, sys
for test in json.load(open('roh/manifest.json')):
    for item in test['attachments']:
        if not item['suggestedHumanReadableName'].endswith('.png'): continue
        name = re.sub(r'_\d+_[0-9A-F-]{36}(?=\.png$)', '', item['suggestedHumanReadableName'])
        shutil.copy('roh/' + item['exportedFileName'], f"{sys.argv[1]}/{'klein-' if os.environ.get('KLEIN') else ''}{name}")
PY
ls "$out" | wc -l
exit $result
