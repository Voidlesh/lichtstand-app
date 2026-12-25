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
| Eine Freigabe für die eigene KI, die der Nutzer oder der Server beendet hat, lebt nie von selbst wieder auf, und nichts gilt als gelöscht, bevor der Server es bestätigt | `SyncEngine` arbeitet nacheinander und fragt `allows` direkt vor dem Senden, Tests in `AbgleichTests` |
| Die App vergisst nie still, dass auf dem Server noch eine Kopie, eine Verbindung oder eine zugesagte Löschung besteht | Eigener Typ `Removals` in eigener Datei, nur eine Bestätigung des Servers oder `giveUp` leert ihn. Tests `neuerCodeVergisstKeineLoeschung`, `nurHierLoeschenHoltNach`, `anmeldungOhneStandWirdGeprueft` |
| Nach einem Erlauben ohne Antwort behauptet die App nie „nichts freigegeben“, und ein Ablehnen danach trennt, was doch entstanden ist | `PairingFlow.isUnclear`, `Removals.Order.known`, bestätigt nur mit `Removals.Checked`, `SyncState.isApprovalOpen`, Tests `erlaubenOhneAntwortKlaertSich`, `ablehnenNachErlaubenOhneAntwortTrennt`, `ablehnenOhneNetzTrenntSpaeter`, `ablehnenWaehrendEinesLoeschens`, `schliessenNachErlaubenOhneAntwort`, `testErlaubenVerloren`, `erlaubenOhneSpeicherplatz` und `testSchliessenNachErlaubenVerloren` |
| Eine verbundene KI ändert nur mit eingeschaltetem Recht, geprüft direkt vor dem Ausführen, und jede Änderung höchstens einmal | `Inbox.decide`, `ActionRunner.receive`, `ChangeInbox`, Tests in `EingangTests`, `testRechte`, `testErlauben` und `testEntzugLaesstVorschlagVerschwinden` |
| Einen Vorschlag der eigenen KI führt nur „Übernehmen“ aus, und nur, wenn der Server ihn gerade bestätigt | `ActionRunner.accept` fragt `ActionHost.clearance`, Tests in `EingangTests` und `testUebernehmenOhneNetz` |
| Nimmt der Nutzer eine Änderung einer KI zurück, setzt sie sich nicht ohne Frage wieder durch, bis sie danach neu gelesen hat | `Inbox.freshness` fragt zuerst, wer zuletzt entschieden hat (`isByUser` ist nie der Stand der KI), `SentCopies`, Tests `rueckgaengigDesNutzersGewinnt`, `werZuruecknimmtEntscheidet` und `eigeneAenderungGelesenIstKeinKonflikt` |
| Text von einer fremden KI erscheint nur als Text, nie als Link oder Markdown, und der Server erfährt nur Zustand und festen Grund | `Text.ganz` mit fertigem String (`Scripts/pruefe.sh`), Typ `ChangeReport`, Test `testMahlzeitMitBefehl` |
| Zustimmung und Freigaben für die eigene KI gelten nur für die Anmeldung, für die sie gegeben wurden | `SyncState.signIn`, geprüft in `SyncEngine.attach`, Tests `neuesIPhoneFragtNeu` und `einrichtungSetztDieAuswahl` |
| Selbst vergebene Namen, die etwas Geschütztes nennen, gehen auf keinem Weg hinaus, auch nicht in einer Kennung | `shareable` in `Fuellung.swift` und `PlannedWorkout.revision`, eine Wortliste für Namen und Gedächtnis (`PrivateWords`), Tests `verborgeneNamen`, `eigeneNamenOhneGeschuetztes`, `gestricheneNamenStehenInKeinerKennung`, `geschuetzteNamenBeimAendernBleibenHier` und `testKanarie` |
| Die 112 steht im Gespräch und beim Schätzen immer da, auch wenn die App im Satz nichts erkennt | `Notrufzeile` hängt an der Ansicht, nicht an einem Zustand, Test `testNotrufSteht`. Die Wortlisten in `Einnahme.swift` verstärken nur, weitere Wörter sind keine Pflicht |
| Unter Uhrzeit und Kopfleiste des Gesprächs scheint nichts durch, auch beim Rollen | `unterLeisteAusblenden()` in `AssistentView`, Test `testLangerVerlauf` misst die Helligkeit im Bild |
| Kein Text endet wegen der Silbentrennung mit „…“ | Beim Messen: `ohneSilbentrennung()` in `RootView` und in `umbruchwache()`, die Wache schlägt in `Bediener.photograph` an, Gegenprobe `testUmbruchwache`. Beim Zeichnen wirkt das nicht, dort zählt nur `Text.ganz(…)`: Pflicht bei Zustimmung und eigener KI (`Scripts/pruefe.sh`), auch in den Antworten des Assistenten |
| Vertrauliche Gespräche stehen in keinem Export und keiner Gerätesicherung und laufen ab, auch mit Beispieldaten | eigener Ordner ohne Sicherung (`FileStore.confidentialFolder`, lässt er sich nicht ausnehmen, wird nichts gespeichert), Aufräumen in `UserData.prune`, Tests `exportOhneVertrauliche`, `vertraulichesLiegtFuerSich`, `aufraeumenTrifftDieEigenenDaten`, `vertraulichesLaeuftAb` und `testNeustartUndAblauf` |
| Geschütztes kommt nicht ins Gedächtnis und nicht wieder heraus | `MemoryBook.checked` und `shareable`, Tests `grenzen`, `verborgeneZeileBleibtHier`, `privatesBleibtHier` und `testKanarie` |
| Steht in einem Gespräch Text aus einer anderen KI, ändert der Assistent bis zu dessen Ende nichts von selbst: Jede Änderung wird ein Vorschlag | `CoachQuestion(foreign:)` ist der einzige Weg aus `MemoryImport`, Kennzeichen an Frage, `Conversation.Item` und `ChatRecord`, entschieden wird in `ActionEngine.plan` (`asProposal`), Tests `fremderTextFragtImmer`, `fremderTextAendertNichtsVonSelbst`, `fremdesGehtMitInsNeueGespraech`, `testFremderTextFragtImmer` und `testFremderTextAendertNichts` |
| Was im Gedächtnis gelöscht, geändert oder ausgeschaltet ist, geht auch mit einem alten Gespräch nicht mehr hinaus | `ChatRecord.memories` und `Conversation.Continuation.otherMemory`, `AppModel.update` meldet jede neue Zeile den Gesprächen (`Gespraeche.know`), Tests `geloeschtesGehtNieWiederHinaus`, `geloeschtWaehrendDerAntwort`, `uebernommenInDerErstenRunde`, `uebernommenVorDemNeustart`, `selbstEingetragenesZaehltMit` und `testGespeichert` |
| Löschen und der Wechsel zu den Beispieldaten halten auch mitten in einer Antwort | `CoachGespraech.save` und `forget`, Test `testMittenInDerAntwort` |
| Um Mitternacht wechselt jede offene Seite auf den neuen Tag, ein gewählter Tag bleibt | Ein Tag als Quelle (Typ `ShownDays`), `checkDay` in `RootView` beim Erscheinen und kurz nach Mitternacht (`DayKey.nextCheck`), `AppModel.day` statt `DayKey.today` in Texten, die offen stehen bleiben, Tests `tageswechsel`, `startAmVorabend`, `naechsterBlickAufDenTag`, `testStartAmVorabend` und `testUeberMitternacht` |
| Ein Eintragsblatt gehört zu dem Tag, an dem es geöffnet wurde, und nennt ihn, wenn er nicht heute ist | Das Ziel des Blatts trägt seinen Tag (`.sheet(item:)`), `TagebuchTagHinweis`, beim Training `DayKey.trainingStart`, Tests `testBlattUeberMitternacht` und `trainingsblattUeberMitternacht` |
| Jeder Markierwert der Kanarienprobe ist ein möglicher Wert und kommt in der Rechnung an | `CanaryValue`, `DayRecord.carriesMarks(until:)`, Test `markierwerteSindMoeglich` |
| Ein Tipp, der im Bedientest nicht ankommt, wird höchstens einmal wiederholt und steht als Warnung am Lauf, ab dem dritten je Teil ist er rot | `Bediener.tap(_:until:)`, `Scripts/tipps.sh` |
| `Vertrag/` passt zum Code | Test `vertragIstGleichDemCode`, neu erzeugen mit `Scripts/vertrag.sh` |

Neue Swift-Dateien einfach in den passenden Ordner legen. Die Ordner sind im Xcode-Projekt synchronisiert, `project.yml` muss dafür nicht geändert werden.
