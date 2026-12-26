# Lichtstand

Eine iPhone- und Apple-Watch-App, die aus deinen Apple-Health-Daten jeden Tag Schlaf, Erholung, Belastung, Stress und Energie berechnet. Lichtstand rechnet auf deinem iPhone, ohne Konto und ohne Werbung. Nur wenn du es einschaltest, gehen deine Fragen, eine Übersicht deines Tages, die zuletzt geöffnete Seite und weitere Werte, die der Assistent dafür braucht, über unseren Server an Claude.

**Stand:** Version 1.1, iOS 26 und watchOS 26, Oberfläche auf Deutsch. Lichtstand ist kein Medizinprodukt.

## Was die App kann

| Bereich | Inhalt |
|---|---|
| Übersicht | Belastung mit Zielbereich, Erholung und Schlaf als Ringe, Hinweise zum Tag, Stress, Energie, Puls, Vitalwerte |
| Journal | Einträge wie Alkohol, Koffein oder Stimmung, Essen mit Suche, Barcode, eigenen Gerichten und Schätzung aus Text oder Foto, auch im Gespräch mit einem Korb zum Prüfen, Wasser und Koffein, Einblicke in Zusammenhänge |
| Fitness | Trainingsstand, Krafttraining mit Pausentimer und Live-Aktivität auf dem Sperrbildschirm, Routinen, Pläne, Übungen, Muskelverteilung |
| Biologie | biologisches Alter mit Verlauf, alle Werte und ihr üblicher Bereich, Laborwerte aus deinem Befund mit Verlauf und Alter aus Blutwerten |
| Lichtstand fragen | beantwortet Fragen zu deinen Werten (Regeln auf dem Gerät, Apple Intelligence oder Claude). Claude trägt auch ein und schlägt Trainingspläne, Routinen und Mahlzeiten vor, übernommen werden Pläne und Mahlzeiten nur von dir. Auf deinen Tipp sucht Claude im Netz und nennt die Quellen. Check-ins erinnern dich zu festen Zeiten an eine Frage deiner Wahl, und eingeschaltet schreibt Claude Karten für Übersicht und Fitness. Ohne Sprachmodell trägt „300 ml Wasser“ das Getränk ein. Alle Änderungen stehen in den Einstellungen und lassen sich zurücknehmen |
| Deine eigene KI | verbindet dein Claude oder ChatGPT mit den Bereichen, die du freigibst. Auf Wunsch darf sie Training, Ernährung und Journal ändern, Pläne und Mahlzeiten bestätigst du. Am Anfang ist alles aus, trennen und löschen geht jederzeit |
| Apple Watch | Stand, Energie, Stress, Nacht, Training mit Puls und Sätzen, Wasser, Komplikationen |
| Kalender (freiwillig) | trägt die Einheiten deines laufenden Plans in einen eigenen Kalender „Lichtstand“ ein. Der Assistent mit Claude darf Termine aus Kalendern lesen, die du einzeln auswählst |
| Wecker | Die Apple Watch weckt dich kurz vor deiner Zeit, sobald du dich bewegst. Spätestens zur eingestellten Zeit klingelt das iPhone, auch stumm und im Fokus. Mach einen Probelauf, bevor du dich zum ersten Mal darauf verlässt, und stell in den ersten Nächten einen zweiten Wecker |
| Widgets | Home-Bildschirm und Sperrbildschirm, darunter die drei Ringe |
| Zyklus (freiwillig) | Kalender für die Periode, geschätzte Spanne der nächsten, eigene Werte je Zyklushälfte. Nicht zur Verhütung geeignet |

Wie jeder Wert entsteht, steht in [docs/BERECHNUNG.md](docs/BERECHNUNG.md), der Aufbau in [docs/ARCHITEKTUR.md](docs/ARCHITEKTUR.md).

## Auf dein iPhone bringen

Du brauchst einen Mac mit Xcode 26 aus dem App Store, ein iPhone mit iOS 26 samt Kabel und eine Apple-ID. Eine Apple Watch mit watchOS 26 ist optional, ein bezahltes Entwicklerkonto nicht nötig.

**1. Xcode vorbereiten**

- Xcode einmal öffnen und unter „Xcode › Settings › Components“ die Plattformen iOS und watchOS laden. watchOS muss auch ohne Uhr da sein, sonst baut die App nicht.
- In denselben Einstellungen unter „Accounts“ mit „+“ deine Apple-ID hinzufügen.

**2. Projekt holen**

Im Programm „Terminal“ eingeben. Ersetze `deinname` durch einen eigenen Namen aus Kleinbuchstaben; er macht die App bei Apple eindeutig.

```
git clone https://github.com/voidorga/lichtstand-app.git
cd lichtstand-app
echo "BUNDLE_PREFIX = de.deinname" > Config/Local.xcconfig
open Lichtstand.xcodeproj
```

Fragt der Mac nach den Entwicklerwerkzeugen, stimm zu und gib danach den ersten Befehl noch einmal ein.

**3. Team wählen**

Links oben das blaue Projektsymbol „Lichtstand“ anklicken, dann den Reiter „Signing & Capabilities“. Bei jedem der vier Targets `Lichtstand`, `LichtstandWidgets`, `LichtstandWatch` und `LichtstandWatchWidgets` unter „Team“ deinen Namen wählen. Kennst du deine Team-ID, reicht stattdessen eine zweite Zeile `DEVELOPMENT_TEAM = …` in `Config/Local.xcconfig`.

**4. Geräte freigeben**

- iPhone anschließen, entsperren und „Vertrauen“ antippen.
- Auf dem iPhone unter „Einstellungen › Datenschutz & Sicherheit › Entwicklermodus“ den Entwicklermodus einschalten und neu starten. Der Eintrag erscheint erst, wenn das iPhone einmal mit Xcode verbunden war.
- Mit Apple Watch: dasselbe auf der Uhr unter „Einstellungen › Datenschutz & Sicherheit › Entwicklermodus“.

**5. Starten**

- Oben in Xcode das Schema „Lichtstand“ und dein iPhone wählen, dann ▶ drücken.
- Meldet das iPhone einen nicht vertrauenswürdigen Entwickler: „Einstellungen › Allgemein › VPN & Geräteverwaltung“ öffnen, deine Apple-ID antippen und vertrauen. Danach noch einmal ▶.
- Die Watch-App kommt mit. Fehlt sie, das Schema „LichtstandWatch“ und deine Uhr wählen und ▶ drücken.

Mit einer kostenlosen Apple-ID läuft die App nach 7 Tagen ab. Dann iPhone anschließen und wieder ▶ drücken, die Daten bleiben erhalten. Lösche die App vorher nicht. Verlass dich nach dem Ablauf nicht auf den Wecker: Installiere die App vorher neu.

Ohne eigene Daten: beim ersten Start „Mit Beispieldaten ansehen“ wählen oder später in den Einstellungen den Demo-Modus einschalten. Beispielwerte sind auch in Widgets und auf der Uhr als „Beispiel“ gekennzeichnet, deine eigenen Einträge bleiben unberührt.

## Befehle

| Zweck | Befehl |
|---|---|
| Regeln und Syntax prüfen | `Scripts/pruefe.sh` |
| Rechenkern testen (Mac oder Linux) | `Scripts/kern.sh` |
| App bauen | `xcodebuild build -project Lichtstand.xcodeproj -scheme Lichtstand -destination 'generic/platform=iOS Simulator'` |
| Oberfläche testen, nur im Simulator | in Xcode ⌘U mit dem Schema „Lichtstand“ |
| Projektdatei neu erzeugen (nur nach Änderungen an `project.yml`) | `xcodegen generate` |

Die Oberflächentests legen in der App Daten an und löschen sie. Die Startargumente dafür wirken deshalb nur im Simulator, auf einem echten iPhone bricht der Testlauf ab, ohne deine Daten anzufassen.

Die CI prüft bei jedem Pull Request Regeln und Rechenkern unter Linux. Bau und Bedienung laufen auf Ansage (siehe `AGENTS.md`, „Wann ein Mac laufen darf“) und legen Bilder jeder Ansicht als Artefakte „bilder-…“ ab.

Die Mac-Jobs laufen auf den Maschinen von GitHub. Einzelne Teile lassen sich zusätzlich zu [Blacksmith](https://docs.blacksmith.sh/) geben, damit weniger Jobs auf eine freie Maschine warten. Das geht nur, wenn das Repo einer GitHub-Organisation gehört und dort die Blacksmith-App installiert ist. Bleiben die Jobs trotzdem in der Warteschlange, in der Organisation unter Actions → Runner groups prüfen, ob öffentliche Repos erlaubt sind.

- Einschalten: `gh variable set BLACKSMITH_TEILE --body '["Schrift"]'`
- Ausschalten, zum Beispiel wenn die Freiminuten verbraucht sind: `gh variable delete BLACKSMITH_TEILE`

## Fremde Dienste

- Wetter (abschaltbar): [Open-Meteo](https://open-meteo.com/), CC BY 4.0. Übertragen wird nur ein auf etwa einen Kilometer gerundeter Standort. Denselben gerundeten Standort bekommt Apple, um den Ortsnamen zu liefern.
- Lebensmittelsuche: [Open Food Facts](https://world.openfoodfacts.org/), ODbL. Übertragen wird nur der Suchbegriff oder Barcode.
- Claude im Gespräch und beim Schätzen von Essen (nur mit Zustimmung und Einladungscode, und nur, wenn die App mit einer Serveradresse gebaut ist): Anthropic, über unseren Server. Übertragen werden deine Fragen und das laufende Gespräch, auch ob du einen Vorschlag übernimmst, eine Übersicht deines heutigen Tages mit Uhrzeit, z. B. Schlaf mit Beginn und Ende, Erholung, Training und Journal, die zuletzt geöffnete Seite, weitere Werte, auch von früheren Tagen, die der Assistent für deine Frage liest, und wie viele Journal-Einträge du nicht freigegeben hast, Alter und Geschlecht, was der Assistent sich über dich merkt, dein Wunsch, wie er mit dir reden soll, beim Schätzen deine Beschreibung oder dein Foto und im Gespräch Fotos, die du anhängst, immer verkleinert und ohne Ort und Aufnahmedaten. Schlägt der Assistent eine Suche im Netz vor, geht erst nach „Suchen“ nur die Frage auf der Karte hinaus, ohne deine Werte. Öffnest du einen Check-in, geht seine Aufgabe wie eine Frage hinaus. Mit eingeschalteten Karten gehen dein heutiger Tag und Mittelwerte der letzten Wochen hinaus, höchstens zweimal am Tag. Fotos speichert die App nicht. Laborwerte, Zyklus, Blutzucker, Blutdruck, deine gestellten Weckzeiten, Name und Geburtsdatum sind nie dabei, eigene Journal-Einträge nur, wenn du sie freigibst. Das gilt für die Daten in der App. Was du selbst in eine Frage schreibst oder fotografierst, geht mit hinaus. Unser Server speichert keine Inhalte. Gespräche und Gemerktes liegen auf deinem iPhone. Ein vertrauliches Gespräch verschwindet dort nach der gewählten Frist, spätestens beim nächsten Öffnen der App, und steht in keinem Export, Anthropic löscht die Nachrichten in der Regel nach 30 Tagen, nur bei einem Verstoß gegen die Nutzungsregeln später. Beschreibungen schätzt auf Wunsch stattdessen das Sprachmodell von Apple auf dem iPhone, dann verlässt nichts das Gerät.
- Termine für den Assistenten (nur mit eigener Zustimmung): Beginn, Ende und Titel aus den Kalendern, die du auswählst, auf demselben Weg an Anthropic. Der Kalender „Lichtstand“ liegt je nach Einstellung in deiner iCloud.
- Deine eigene KI (nur mit eigener Zustimmung und Einladungscode, und nur, wenn die App mit einer Serveradresse gebaut ist): Die freigegebenen Bereiche der letzten 90 Tage liegen verschlüsselt auf unserem Server in Frankfurt, er kann sie lesen. Die KI, die du verbindest, bekommt sie, sobald sie danach fragt. Laborwerte, Zyklus, Blutdruck, Blutzucker und Weckzeiten gehen nie hinaus. Erlaubst du ihr Änderungen, liegen ihre Vorschläge auf dem Server, bis die App sie holt. Zurück geht nur, was daraus wurde (übernommen, wartet, abgelehnt, zurückgenommen). Ohne Übertragung verschwindet die Kopie nach 30 Tagen.
- In der Gerätesicherung deines iPhones sind alle eigenen Daten enthalten, auch die Laborwerte, aber keine vertraulichen Gespräche.

## Fremde Daten

- Die Bestandsliste der Übungen (welche Übung, welche Muskeln, welches Gerät) stützt sich auf [free-exercise-db](https://github.com/yuhonas/free-exercise-db), Unlicense. Namen und Hinweise sind eigene Texte, Bilder werden nicht übernommen.
