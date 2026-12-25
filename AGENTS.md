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
| Vertrauliche Gespräche stehen in keinem Export und keiner Gerätesicherung und laufen ab, auch mit Beispieldaten | eigener Ordner ohne Sicherung (`FileStore.confidentialFolder`, lässt er sich nicht ausnehmen, wird nichts gespeichert), Aufräumen in `UserData.prune`, Tests `exportOhneVertrauliche`, `vertraulichesLiegtFuerSich`, `aufraeumenTrifftDieEigenenDaten`, `vertraulichesLaeuftAb` und `testNeustartUndAblauf` |
| Eine Mahlzeit aus dem Gespräch steht erst nach „Eintragen“ auf der Prüfseite im Tagebuch, auch nach Abbruch und Neustart; der Korb eines vertraulichen Gesprächs verschwindet mit ihm | `log_meal` wartet immer (`.always` im Katalog), `UserCollections.confidentialBaskets`, `KorbTests`, Tests `testKorb` und `testVertraulicherKorb` |
| Kein Foto bleibt gespeichert | `Conversation.Item` kennt nur `hasPhoto`, `ChatRecord` nimmt keine Bilder auf, `KorbTests`, Test `testFoto` durchsucht den Speicher der App (`fotospuren`, mit Gegenprobe) |
| Mit „Senden“ geht nur hinaus, was gerade im Eingabefeld steht, Text und Foto. „Nochmal versuchen“ sendet die Frage, unter der es im Gespräch steht; liegt sie ohne Netz wieder im Feld, zählt auch dort nur das Feld | Eine Quelle: `CoachGespraech.entry`, Test `testNurSichtbaresGehtHinaus` |
| Kein Foto wandert in ein anderes Gespräch. Setzt die App ein beendetes in einem neuen fort, geht das Feld mit, vertraulich bleibt vertraulich | Typ `EntryMove`, benutzt in `Gespraeche` (`kept` und `continued`), Tests `wasInsAndereGespraechMitgeht` und `testFotoWandertNicht` (nur der Wechsel von Hand) |
| Wer sein Essen beschreibt, bekommt überall dieselbe strenge Notfallprüfung, auch im Gespräch nach „Beschreiben“ und bei „Essen schätzen“ | `CoachQuestion.meal`, Tests `notfallpruefungBeimBeschreiben`, `notfallpruefungBeimSchaetzen`, `zurueckgelegtesSchaetzenBleibtStreng`, `beschreibenWieAufDerSchaetzseite`, `hinweisBeimBeschreibenJedesMal` und `testNotfallBeimBeschreiben` |
| Jeder Weg, den ein Fehlertext nennt, hat einen Knopf | `ServerProblem.text` und `remedies`, Test `mitFotoNenntDerTextNurVorhandeneWege` |
| Text auf einem Foto löst keine Aktion aus | Eine Frage mit Foto ist immer `isForeign`, entschieden wird in `ActionEngine.blocked` und `asProposal`, `KorbTests` und Test `testTextAufDemFoto` |
| Was über „vertraulich“ dasteht, gilt auch beim Speichern: Kommt die erste Frage ohne Netz zurück, ist alles wieder offen | Ein Zustand (Typ `ConversationStage`, geplant oder begonnen) für Anzeige, Umschalten, Speichern und Aufräumen, Tests `umschaltenNachErsterFrageOhneNetz`, `nieInBeidenListen` und `testVertraulichOhneNetz` |
| „Nochmal versuchen“ sendet nur die Frage, unter der es steht | `ChatEngine.unsent`, `withdraw` und `openQuestion`, Tests `neuerVersuchSendetDieLetzteFrage`, `zurueckgelegteFrageIstWeg` und `entferntesFotoGehtAuchSpaeterNichtHinaus` |
| Geschütztes kommt nicht ins Gedächtnis und nicht wieder heraus | `MemoryBook.checked` und `shareable`, Tests `grenzen`, `verborgeneZeileBleibtHier`, `privatesBleibtHier` und `testKanarie` |
| Steht in einem Gespräch Text aus einer anderen KI, ändert der Assistent bis zu dessen Ende nichts von selbst: Mit Vorschau wird es ein Vorschlag, sonst lehnt die App ab | `CoachQuestion(foreign:)` ist der einzige Weg aus `MemoryImport`, Kennzeichen an Frage, `Conversation.Item` und `ChatRecord`, entschieden wird in `ActionEngine.blocked` und `asProposal`, Tests `fremderTextFragtImmer`, `fremderTextAendertNichtsVonSelbst`, `fremdesGehtMitInsNeueGespraech`, `testFremderTextFragtImmer` und `testFremderTextAendertNichts` |
| Was im Gedächtnis gelöscht, geändert oder ausgeschaltet ist, geht auch mit einem alten Gespräch nicht mehr hinaus | `ChatRecord.memories` und `Conversation.Continuation.otherMemory`, `AppModel.update` meldet jede neue Zeile den Gesprächen (`Gespraeche.know`), das prüft `Scripts/pruefe.sh`. Verglichen wird mit `Memory.compared`: Groß und klein, Leerzeichen und Satzzeichen am Rand zählen nicht. Grenzen: Ein anders formulierter Satz wird nicht erkannt, und Gespräche ohne Gemerktes zählen nicht mit, dort stammt der Satz aus dem Gespräch selbst. Tests `geloeschtesGehtNieWiederHinaus`, `geloeschtWaehrendDerAntwort`, `uebernommenInDerErstenRunde`, `uebernommenVorDemNeustart`, `selbstEingetragenesZaehltMit`, `selbstEingetragenesVorDemNeustart` und `testGespeichert` |
| Löschen und der Wechsel zu den Beispieldaten halten auch mitten in einer Antwort | `CoachGespraech.save` und `forget`, Test `testMittenInDerAntwort` |
| Um Mitternacht wechselt jede offene Seite auf den neuen Tag, ein gewählter Tag bleibt | Ein Tag als Quelle (Typ `ShownDays`), `checkDay` in `RootView` beim Erscheinen und kurz nach Mitternacht (`DayKey.nextCheck`), `AppModel.day` statt `DayKey.today` in Texten, die offen stehen bleiben, Tests `tageswechsel`, `startAmVorabend`, `naechsterBlickAufDenTag`, `testStartAmVorabend` und `testUeberMitternacht` |
| Ein Eintragsblatt gehört zu dem Tag, an dem es geöffnet wurde, der Korb zum Tag der Mahlzeit, und beide nennen ihn, wenn er nicht heute ist | Das Ziel des Blatts trägt seinen Tag (`.sheet(item:)`), `TagebuchTagHinweis`, beim Training `DayKey.trainingStart`, Tests `testBlattUeberMitternacht`, `testKorbUeberMitternacht`, `korbBehaeltSeinenTag` und `trainingsblattUeberMitternacht` |
| Jeder Markierwert der Kanarienprobe ist ein möglicher Wert und kommt in der Rechnung an | `CanaryValue`, `DayRecord.carriesMarks(until:)`, Test `markierwerteSindMoeglich` |
| Ein Tipp, der im Bedientest nicht ankommt, wird höchstens einmal wiederholt und steht als Warnung am Lauf, ab dem dritten je Teil ist er rot | `Bediener.tap(_:until:)`, `Scripts/tipps.sh` |
| `Vertrag/` passt zum Code | Test `vertragIstGleichDemCode`, neu erzeugen mit `Scripts/vertrag.sh` |

Neue Swift-Dateien einfach in den passenden Ordner legen. Die Ordner sind im Xcode-Projekt synchronisiert, `project.yml` muss dafür nicht geändert werden.
