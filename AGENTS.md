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
| Die Weckzeit geht nie an Assistent, Aktionen, Export für die KI, den Server oder `Vertrag/`, auch nicht über Bettzeit oder Energieverlauf | `Fuellung.swift` entfernt sie aus den Berichten, im Typ `ShareableSleep` dürfen die Zeiten der kommenden Nacht fehlen, `Scripts/pruefe.sh`, Tests `kanarieWeckzeit`, `kanarieWeckzeitImGespraech`, `geschuetztesLoestKeinenStandAus` und `testKanarie` |
| Aktionen, Export und `Vertrag/` kennen keine geschützten Daten | Modul `LichtstandAktionen` hat dafür keinen Datentyp, `Scripts/pruefe.sh`, Tests `kanarie`, `kanarieAnAnderenTagen` und `kanarieImCoach` |
| Vorbereitete Fragen mit nicht freigegebenen Einträgen gehen an kein Sprachmodell | Typen `CoachQuestion` und `OutgoingText`, `Scripts/pruefe.sh`, Tests `rueckfragenZuHinweisenBleibenHier` und `testKanarie` |
| An Claude geht nur, was `ServerCall` kennt, und nur mit Zustimmung | Typen `ServerCall`, `OutgoingText`, `OutgoingReply`, `OutgoingPhoto`, Prüfung in `ServerSession`, `Scripts/pruefe.sh` (kein direkter Weg, keine Adresse im Repo), Tests `jederAusgangZumServer` und `testKanarie` |
| Jeder Block einer Anfrage an Claude steht in der Zustimmung | Typ `SharedWithClaude`, Test `zustimmungNenntJedenBlock` |
| Wer für Assistent oder eigene KI Werte liest, wartet auf das Laden und auf alles bis dahin Eingetragene, auch mitten im Gespräch; eine Bestätigung wartet nicht auf die Berichte | Typ `Settled` (nur `Recalculation` stellt ihn aus), `ActionHost.recalculate()` ohne `async`, Tests `frageGleichNachDemEintrag`, `belegErstNachDemLaden`, `lesenGleichNachDemEintrag`, `eintragNebenDemGespraech`, `modellAufDemIPhoneBekommtNeueWerte` und `bestaetigungWartetNichtAufDasRechnen` |
| Die 112 steht im Gespräch und beim Schätzen immer da, auch wenn die App im Satz nichts erkennt | `Notrufzeile` hängt an der Ansicht, nicht an einem Zustand, Test `testNotrufSteht`. Die Wortlisten in `Einnahme.swift` verstärken nur, weitere Wörter sind keine Pflicht |
| Unter Uhrzeit und Kopfleiste des Gesprächs scheint nichts durch, auch beim Rollen | `unterLeisteAusblenden()` in `AssistentView`, Test `testLangerVerlauf` misst die Helligkeit im Bild |
| Kein Text endet wegen der Silbentrennung mit „…“ | `ohneSilbentrennung()` in `RootView`, `umbruchwache()` an Gespräch, Einrichtung und Schätzen (`Bediener.photograph` schlägt an), Gegenprobe `testUmbruchwache` |
| Um Mitternacht wechselt jede offene Seite auf den neuen Tag, ein gewählter Tag bleibt | Ein Tag als Quelle (Typ `ShownDays`), `checkDay` in `RootView` beim Erscheinen und kurz nach Mitternacht (`DayKey.nextCheck`), `AppModel.day` statt `DayKey.today` in Texten, die offen stehen bleiben, Tests `tageswechsel`, `startAmVorabend`, `naechsterBlickAufDenTag`, `testStartAmVorabend` und `testUeberMitternacht` |
| Ein Eintragsblatt gehört zu dem Tag, an dem es geöffnet wurde, und nennt ihn, wenn er nicht heute ist | Das Ziel des Blatts trägt seinen Tag (`.sheet(item:)`), `TagebuchTagHinweis`, beim Training `DayKey.trainingStart`, Tests `testBlattUeberMitternacht` und `trainingsblattUeberMitternacht` |
| Jeder Markierwert der Kanarienprobe ist ein möglicher Wert und kommt in der Rechnung an | `CanaryValue`, `DayRecord.carriesMarks(until:)`, Test `markierwerteSindMoeglich` |
| Ein Tipp, der im Bedientest nicht ankommt, wird höchstens einmal wiederholt und steht als Warnung am Lauf, ab dem dritten je Teil ist er rot | `Bediener.tap(_:until:)`, `Scripts/tipps.sh` |
| `Vertrag/` passt zum Code | Test `vertragIstGleichDemCode`, neu erzeugen mit `Scripts/vertrag.sh` |
| Ein Mac läuft nur auf Ansage, und jede Testklasse steht in der Liste der Teile | `Scripts/teile.sh` (einzige Liste, Beispiele in `Scripts/teile-test.sh`), `Scripts/pruefe.sh`, `Scripts/pruefe.sh` (jeder Mac-Job hängt an `kern` und der Liste), Commit-Status „Alle Teile“ |

Neue Swift-Dateien einfach in den passenden Ordner legen. Die Ordner sind im Xcode-Projekt synchronisiert, `project.yml` muss dafür nicht geändert werden.

## Wann ein Mac laufen darf

Alle Läufe teilen sich 5 Macs, ein voller Lauf braucht rund 6 Mac-Stunden. Pushs und `main` laufen deshalb nur unter Linux. Ein Mac darf erst laufen, wenn Linux grün und der Code geprüft ist, und dann nur für den eigenen Teil. Alle Teile laufen genau einmal vor dem Merge, auf dem endgültigen Stand.

- Eigener Teil oder einzelner Test: `gh workflow run ci.yml --ref <Branch> -f 'teile=["Ablauf"]'` oder `-f 'teile=["KIServer/testAbbrechen"]'`. Ein einzelner Test läuft nur auf dem großen iPhone, ohne die Zusatzläufe des Teils.
- Alle Teile am PR: Label `alle-teile` setzen (nach dem Öffnen). Nach einem weiteren Push das Label entfernen und neu setzen. Hat der PR einen Konflikt mit `main`, startet GitHub nichts, auch nicht durch das Label. Von Hand: `-f teile=alle` (prüft den Branch allein, ohne `main`).
- Der Commit-Status „Alle Teile“ steht am PR auf „pending“, bis alle Teile für genau diesen Stand gelaufen sind. Nur dann wird er grün, sonst rot. Ohne grünen Status wird nicht gemergt.
