# Arbeitsregeln

- Zuerst `docs/ARCHITEKTUR.md` lesen, für Formeln `docs/BERECHNUNG.md`.
- Sprache: Oberfläche und Doku deutsch, Bezeichner im Code englisch, Dateikommentare knapp und deutsch.
- Nie direkt auf `main` arbeiten, gemergt wird nur auf Ansage des Nutzers.

| Regel | erzwungen durch |
|---|---|
| Rechenkern kennt weder SwiftUI noch HealthKit | CI-Job „Rechenkern“ baut unter Linux |
| Farben nur aus `Theme` | `Scripts/pruefe.sh` |
| Keine TODO, Platzhalter oder leeren Knöpfe | `Scripts/pruefe.sh` |
| Jede Datei ist gültiges Swift | `Scripts/pruefe.sh` (`swiftc -parse`) und CI-Job „App“ |
| Formeln haben Tests | `Scripts/kern.sh` |
| Jede gelesene Messgröße (`DayRecord`) wird angezeigt oder verrechnet | `Scripts/pruefe.sh` |
| Jede eigene Sammlung wird gespeichert, geladen und exportiert | Test zu `UserCollections.files` |
| Beispieldaten überschreiben nie eigene Daten | Typ `UserData`, Test und UI-Test |
| Zyklusdaten gehen nie an Coach, Widgets, Uhr, Mitteilungen oder Austausch | `Scripts/pruefe.sh`: Die Namen sind überall verboten, außer in einer festen Dateiliste. Ein Hilfswert mit harmlosem Namen in einer erlaubten Datei käme durch, deshalb dort beim Ändern darauf achten |

Neue Swift-Dateien einfach in den passenden Ordner legen. Die Ordner sind im Xcode-Projekt synchronisiert, `project.yml` muss dafür nicht geändert werden.
