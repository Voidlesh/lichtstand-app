#!/usr/bin/env python3
"""Übersetzt das Protokoll eines gescheiterten Hochladens in feste Hinweise. Aufruf: upload_fehler.py <Protokoll>
Das Repo ist öffentlich, und Apples Meldungen können den Klarnamen des Kontos enthalten: Aus dem Protokoll wird deshalb nie Text ausgegeben, nur Apples Fehlernummern."""
import re, sys

HINTS = [
    (r'cloud signing permission|cloud-managed', 'Der Schlüssel darf nicht für die Verteilung signieren. Lösung: Teamschlüssel mit der Rolle Admin (Schritt 4).'),
    (r'authentication failed|not_authorized|unauthorized|status(?: code)?:? 40[13]|credentials', 'Apple nimmt den Schlüssel nicht an. Lösung: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 und APPLE_TEAM_ID prüfen (Schritt 4).'),
    (r'application-groups|app groups|healthkit|no profiles? for|provisioning profile', 'Kennungen oder Berechtigungen passen nicht. Lösung: Haken und App Group bei allen vier App IDs prüfen (Schritt 2).'),
    (r'app record|no suitable application|downloading app information', 'App Store Connect kennt die App nicht. Lösung: App mit dieser Bundle ID anlegen (Schritt 3).'),
    (r'agreement', 'Ein Vertrag fehlt oder ist abgelaufen. Lösung: in App Store Connect und auf developer.apple.com annehmen.'),
    (r'already been used|redundant binary|bundle version must be higher|previously uploaded', 'Diese Build-Nummer gibt es schon. Lösung: Workflow neu starten.'),
    (r'maximum number of .*certificates', 'Zu viele Zertifikate im Konto. Lösung: alte auf developer.apple.com widerrufen.'),
]
errors = [line for line in open(sys.argv[1], encoding='utf-8', errors='replace') if re.search(r'error|ITMS-|fail', line, re.I)]
found = [hint for pattern, hint in HINTS if any(re.search(pattern, line, re.I) for line in errors)]
for hint in found or ['Unbekannte Ursache.']: print('-', hint)
codes = sorted({code for line in errors for code in re.findall(r'ITMS-\d+', line)})
if codes: print('- Fehlernummern von Apple:', ', '.join(codes))
