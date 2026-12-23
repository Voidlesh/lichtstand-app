#!/usr/bin/env python3
"""Prüft ein Archiv auf das, woran App Store Connect oder die App selbst sonst erst nach dem Hochladen scheitert.
Aufruf: archiv_pruefen.py <Archiv> <Bundle-Prefix> <Build-Nummer>"""
import pathlib, plistlib, subprocess, sys

archive, prefix, number = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3]
app = archive / 'Products/Applications/Lichtstand.app'
watch = app / 'Watch/LichtstandWatch.app'
health = 'com.apple.developer.healthkit'
bundles = {  # Ordner: (Kennung, braucht Health)
    app: ('lichtstand', True),
    app / 'PlugIns/LichtstandWidgets.appex': ('lichtstand.widgets', False),
    watch: ('lichtstand.watch', True),
    watch / 'PlugIns/LichtstandWatchWidgets.appex': ('lichtstand.watch.widgets', False),
}
errors = []
def check(ok, text):
    if not ok: errors.append(text)
def run(*command): return subprocess.run(command, capture_output=True, check=True).stdout

versions = set()
for path, (identifier, needs_health) in bundles.items():
    name = path.name
    if not path.is_dir():
        errors.append(f'{name} fehlt im Archiv'); continue
    info = plistlib.loads((path / 'Info.plist').read_bytes())
    versions.add(info['CFBundleShortVersionString'])
    check(info['CFBundleIdentifier'] == f'{prefix}.{identifier}', f"{name}: Kennung ist {info['CFBundleIdentifier']}")
    check(info['CFBundleVersion'] == number, f"{name}: Build-Nummer ist {info['CFBundleVersion']} statt {number}")
    check(int(info.get('DTXcode', '0')) >= 2600, f"{name}: mit zu altem Xcode gebaut ({info.get('DTXcode')})")
    rights = plistlib.loads(run('codesign', '-d', '--entitlements', '-', '--xml', str(path)) or plistlib.dumps({}))
    check(rights.get('com.apple.security.application-groups') == [f'group.{prefix}.lichtstand'], f'{name}: App Group fehlt in der Signatur')
    check(rights.get(health, False) == needs_health, f'{name}: Health-Berechtigung falsch')
    check(not rights.get('get-task-allow'), f'{name}: ist als Debug-Fassung signiert')
    binary = path / info['CFBundleExecutable']
    archs = run('lipo', '-archs', str(binary)).decode().split()
    check('arm64' in archs, f'{name}: ohne 64 Bit ({archs})')
    print(f"{name}: {info['CFBundleIdentifier']} {info['CFBundleShortVersionString']} ({info['CFBundleVersion']}), {' '.join(archs)}")
for path in (app, watch):
    if path.is_dir():
        icons = plistlib.loads((path / 'Info.plist').read_bytes()).get('CFBundleIcons', {})
        check(icons.get('CFBundlePrimaryIcon', {}).get('CFBundleIconName') == 'AppIcon', f'{path.name}: Symbol fehlt')
check(len(versions) == 1, f'Verschiedene Versionen: {versions}')

if app.is_dir():
    info = plistlib.loads((app / 'Info.plist').read_bytes())
    check('ITSAppUsesNonExemptEncryption' in info, 'Angabe zur Verschlüsselung fehlt, App Store Connect würde bei jedem Build fragen')
    check((app / 'PrivacyInfo.xcprivacy').is_file(), 'PrivacyInfo.xcprivacy fehlt in der App')
    check(any((archive / 'dSYMs').glob('Lichtstand.app.dSYM')), 'Symbole für Absturzberichte fehlen')

for error in errors: print('FEHLER:', error)
print('Archiv in Ordnung.' if not errors else f'{len(errors)} Fehler im Archiv.')
sys.exit(1 if errors else 0)
