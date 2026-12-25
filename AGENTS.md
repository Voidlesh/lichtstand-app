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
| Wer Typen aus Foundation benutzt, importiert es in derselben Datei | `Scripts/pruefe.sh` |
| Formeln haben Tests | `Scripts/kern.sh` |
| Kein Dateiname doppelt im selben Modul | `Scripts/pruefe.sh` |
| Jede gelesene Messgröße (`DayRecord`) wird angezeigt oder verrechnet | `Scripts/pruefe.sh` |
| Jede eigene Sammlung wird gespeichert, geladen und exportiert | Test zu `UserCollections.files` |
| Beispieldaten überschreiben nie eigene Daten | Typ `UserData`, Test und UI-Test |
| Laborwerte, Export und alle eigenen Daten nur in den Dateien der Liste | `Scripts/pruefe.sh` (`guarded`) |
| Zyklusdaten gehen nie an Coach, Widgets, Uhr, Mitteilungen oder Austausch | `Scripts/pruefe.sh` (`guarded`: Namen und Sammeltypen nur in festen Dateien, in Einstiegsdateien nur feste Ausdrücke) und UI-Test `testKanarie` (Werte ändern nichts am Text für ein Sprachmodell). Ein harmlos benannter Hilfswert in einer erlaubten Datei bleibt möglich, dort beim Ändern darauf achten |
| Die Weckzeit geht nie an Assistent, Aktionen, Export für die KI oder `Vertrag/`, auch nicht über Bettzeit oder Energieverlauf | `Fuellung.swift` entfernt sie aus den Berichten, im Typ `ShareableSleep` dürfen die Zeiten der kommenden Nacht fehlen, `Scripts/pruefe.sh`, Tests `kanarieWeckzeit` und `testKanarie` |
| Aktionen, Export und `Vertrag/` kennen keine geschützten Daten | Modul `LichtstandAktionen` hat dafür keinen Datentyp, `Scripts/pruefe.sh`, Tests `kanarie` und `kanarieImCoach` |
| Vorbereitete Fragen mit nicht freigegebenen Einträgen gehen an kein Sprachmodell | Typen `CoachQuestion` und `OutgoingText`, `Scripts/pruefe.sh`, Tests `rueckfragenZuHinweisenBleibenHier` und `testKanarie` |
| Wer für Assistent oder eigene KI Werte liest, wartet auf das Laden und auf alles bis dahin Eingetragene; eine Bestätigung wartet nicht auf die Berichte. Gilt je Lesen: Im laufenden Gespräch behält ein Sprachmodell die Werte vom Anfang | Typ `Settled` (nur `Recalculation` stellt ihn aus), `ActionHost.recalculate()` ohne `async`, Tests `frageGleichNachDemEintrag`, `belegErstNachDemLaden` und `bestaetigungWartetNichtAufDasRechnen` |
| `Vertrag/` passt zum Code | Test `vertragIstGleichDemCode`, neu erzeugen mit `Scripts/vertrag.sh` |

Neue Swift-Dateien einfach in den passenden Ordner legen. Die Ordner sind im Xcode-Projekt synchronisiert, `project.yml` muss dafür nicht geändert werden.
