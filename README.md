# Lichtstand

Eine iPhone- und Apple-Watch-App, die aus deinen Apple-Health-Daten jeden Tag Schlaf, Erholung, Belastung, Stress und Energie berechnet. Alles passiert auf dem Gerät: kein Konto, kein eigener Server, keine Werbung.

**Stand:** Version 1.0, iOS 26 und watchOS 26, Oberfläche auf Deutsch. Lichtstand ist kein Medizinprodukt.

## Was die App kann

| Bereich | Inhalt |
|---|---|
| Heute | Schlafwert, Erholung und Belastung mit Zielbereich, dazu Stress, Energie, Vitalwerte und Tagesablauf |
| Tagebuch | Einträge wie Alkohol, Koffein oder Stimmung, Ernährung mit Suche und Barcode, Wasser, Einblicke in Zusammenhänge |
| Training | Trainingsstand, Krafttraining mit Pausentimer, Routinen, Pläne, Übungen, Muskelverteilung |
| Körper | biologisches Alter, alle Werte im Verlauf |
| Falter | Begleiter, der Fragen zu deinen Werten beantwortet (Regeln auf dem Gerät, Apple Intelligence oder dein eigener Claude-Schlüssel) |
| Apple Watch | Stand, Energie, Nacht, Training mit Puls und Sätzen, Wasser, Komplikationen |
| Widgets | Home-Bildschirm und Sperrbildschirm |

Wie jeder Wert entsteht, steht in [docs/BERECHNUNG.md](docs/BERECHNUNG.md), der Aufbau in [docs/ARCHITEKTUR.md](docs/ARCHITEKTUR.md).

## Auf dem Mac starten

Du brauchst Xcode 26, ein iPhone mit iOS 26 und eine Apple-ID. Ein bezahltes Entwicklerkonto ist nicht nötig.

1. Repo klonen und `Lichtstand.xcodeproj` öffnen.
2. Datei `Config/Local.xcconfig` anlegen (sie wird nicht hochgeladen):
   ```
   BUNDLE_PREFIX = de.deinname
   DEVELOPMENT_TEAM = DEINETEAMID
   ```
   Die Team-ID steht in Xcode unter „Settings › Accounts“. Der Prefix muss dir gehören, sonst lehnt Apple die Signatur ab.
3. iPhone anschließen, Schema „Lichtstand“ und dein iPhone wählen, auf „Run“ drücken.
4. Beim ersten Mal auf dem iPhone: Entwicklermodus einschalten („Datenschutz & Sicherheit“) und dem Zertifikat vertrauen („Allgemein › VPN & Geräteverwaltung“).
5. Die Watch-App installiert Xcode mit. Fehlt sie, das Schema „LichtstandWatch“ mit deiner Uhr starten.

Mit einer kostenlosen Apple-ID läuft die Installation nach 7 Tagen ab. Dann noch einmal auf „Run“ drücken, die Daten bleiben erhalten.

Ohne eigene Daten: beim ersten Start „Mit Beispieldaten ansehen“ wählen oder später in den Einstellungen den Demo-Modus einschalten.

## Befehle

| Zweck | Befehl |
|---|---|
| Regeln und Syntax prüfen | `Scripts/pruefe.sh` |
| Rechenkern testen (Mac oder Linux) | `Scripts/kern.sh` |
| App bauen | `xcodebuild build -project Lichtstand.xcodeproj -scheme Lichtstand -destination 'generic/platform=iOS Simulator'` |
| Oberfläche testen | in Xcode ⌘U mit dem Schema „Lichtstand“ |
| Projektdatei neu erzeugen (nur nach Änderungen an `project.yml`) | `xcodegen generate` |

Die CI prüft bei jedem Pull Request Regeln, Rechenkern, Bau und Bedienung und legt Bilder jeder Ansicht als Artefakte „bilder-…“ ab.

## Fremde Dienste

- Wetter (abschaltbar): [Open-Meteo](https://open-meteo.com/), CC BY 4.0. Übertragen wird nur ein auf etwa einen Kilometer gerundeter Standort.
- Lebensmittelsuche: [Open Food Facts](https://world.openfoodfacts.org/), ODbL. Übertragen wird nur der Suchbegriff oder Barcode.
- Claude als Begleiter (nur mit eigenem Schlüssel und Zustimmung): Anthropic.
