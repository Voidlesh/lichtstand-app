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
| Formeln haben Tests | `swift test --package-path Packages/LichtstandKit` |

Neue Swift-Dateien einfach in den passenden Ordner legen. Die Ordner sind im Xcode-Projekt synchronisiert, `project.yml` muss dafür nicht geändert werden.
