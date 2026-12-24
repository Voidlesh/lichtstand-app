# Architektur

Lichtstand ist eine eigenständige iPhone- und Apple-Watch-App (iOS 26, watchOS 26, Swift, SwiftUI). Sie liest Apple Health, rechnet alles auf dem Gerät und braucht weder Konto noch Server noch bezahltes Entwicklerkonto.

## Schichten

| Ordner | Aufgabe | darf benutzen |
|---|---|---|
| `Packages/LichtstandKit/Sources/LichtstandKit` | Datentypen und alle Berechnungen, reines Foundation, läuft unter Linux | nichts |
| `…/LichtstandAktionen` | Aktionen für Assistent und eigene KI, Export je Bereich. Eigener Datentyp ohne Laborwerte, Zyklus, Blutzucker, Blutdruck und Namen | Kit |
| `…/LichtstandUI` | Farben, Schrift, gemeinsame Bausteine | Kit |
| `…/LichtstandHealth` | HealthKit lesen und schreiben (iPhone und Watch) | Kit |
| `App/` | iPhone-App: `Kern/` (Zustand, Speicher, Dienste), `Bereiche/<Name>/` (Oberflächen) | alles oben |
| `Watch/` | Watch-App | alles oben |
| `Widgets/`, `WatchWidgets/`, `WidgetsGemeinsam/`, `WidgetsAnsichten/`, `KomplikationAnsichten/` | Widgets, Komplikationen und die Live-Aktivität des Krafttrainings; der gemeinsame Teil liegt in beiden Targets, die Ansichten zusätzlich in den UI-Tests, die sie zeichnen; Widgets und Komplikationen lesen nur den `Snapshot` aus der App Group | Kit, UI |

Datenfluss: HealthKit → `DayRecord` je Tag → `Engine.run(EngineInput)` → `EngineOutput` → `AppModel` → Oberfläche. Oberflächen rechnen nichts selbst. Jede Messgröße in `DayRecord` wird in `App/Bereiche` gezeigt oder in der Rechnung benutzt, das prüft `Scripts/pruefe.sh`.

Zugriff auf Apple Health: `AppModel.needsHealthAccess` ist wahr, solange iOS noch nicht gefragt hat, `requestHealthAccess()` zeigt den Dialog. Ohne Zugriff lädt die App normal, nur ohne Messwerte. Getränke und Gewicht liegen dann in `UserCollections.localValues` und ziehen beim nächsten Laden nach Apple Health um, sobald es sie annimmt. Verweigerte Leserechte meldet iOS nicht, die Werte fehlen einfach.

## Datenhaltung

- `UserCollections` enthält alles, was der Nutzer einträgt. Geändert wird es nur über `AppModel.update(…)`, das auch sichert und neu rechnet. `LocalStore` schreibt eine JSON-Datei je Sammlung.
- Eine neue Sammlung braucht eine Eigenschaft in `UserCollections` und einen Eintrag in `UserCollections.files`. Speichern, Laden und Export folgen daraus; ein Test meldet einen fehlenden Eintrag.
- `UserData` trennt eigene Daten und Beispieldaten. Oberflächen lesen `AppModel.data`, gespeichert und exportiert werden nur die eigenen.
- `RecordCache` hält die Messwerte. Jeder Ladevorgang bekommt ein Ticket: Wurde währenddessen etwas eingetragen oder umgeschaltet, wird sein Ergebnis verworfen und neu geladen.
- `Recalculation` rechnet die Berichte nach jeder Änderung neu, immer nur einmal gleichzeitig. Wer einträgt oder zurücknimmt, meldet das nur an (`recalculate()`) und wartet nicht: Die Bestätigung erscheint, sobald der Eintrag in Apple Health oder auf der Platte liegt. Wer frische Werte braucht, wartet mit `settled()` auf den Beleg `Settled`. Den gibt es erst nach dem ersten Laden, auch einem gescheiterten, und er deckt alles ab, was bis zum Aufruf eingetragen war. Ohne ihn lassen sich `ReadContext` und `CoachValues` nicht bauen. Er gilt nur für dieses eine Lesen: Ein Gespräch mit einem Sprachmodell behält die Werte von seinem Anfang, spätere Einträge kennt es erst in einem neuen Gespräch. Tagessummen zum Eintragen (`entered`) zeigen einen Eintrag sofort, Berichte erst nach dem Rechnen. Widgets und Uhr bekommen den Stand, sobald nichts mehr einzurechnen ist. Wird die App vorher angehalten, geschieht das beim nächsten Öffnen.
- Im Demo-Modus schreibt die App nichts nach Apple Health. `Snapshot.isDemo` sagt es Widgets und Uhr, die „Beispiel“ dazuschreiben. Wasser zählt die Uhr dann nur bei sich; Trainings zeichnet sie nach einer Rückfrage echt auf.
- Kleine Merker wie Zustimmungen liegen in `UserDefaults.standard`. „Alle eigenen Daten löschen“ leert sie mit, der Claude-Schlüssel liegt im Schlüsselbund und wird ebenfalls gelöscht.

Fehler und Hinweise gehen an `AppModel.notice`. Offene Journal-Blätter zeigen sie selbst, sonst erscheint `HinweisFenster` über allem, auch über Blättern und dem laufenden Training.

## Laborwerte

Mitgelieferte Werte stehen in `LabCatalog`, eigene in `UserCollections.labMarkers`, Ergebnisse in `labResults`, immer in der Einheit und mit dem Bereich aus dem Befund. Umgerechnet wird nur zum Anzeigen (`LabHistory`) und für `PhenoAge`. `LabMarker.low`, `high` und `anchor` fangen nur Tippfehler ab und werden nie gezeigt. Laborwerte laufen nicht durch `Engine` und gehen nicht nach Apple Health.

Sie gehen an keine KI, auch nicht mit Zustimmung, und nicht an Uhr oder Widgets; das gilt auch für das Alter aus Blutwerten. `Scripts/pruefe.sh` (`guarded`) erlaubt die Namen der Laborwerte, den Export und den ganzen Datenbestand nur in einer festen Liste von Dateien. Das ist ein Textmuster: Ein Zugriff ohne die Namen, ein Weg über die Berechnung, fällt nicht immer auf. Dafür trägt der UI-Test `testKanarie` auffällige Werte ein und verlangt, dass der Text für ein Sprachmodell gleich bleibt (`Kanarienprobe`, je Datenart eine Probe).

Jede Frage an den Assistenten geht durch `QuestionTopic.route` (`CoachGespraech.deliver`): Krise, Beschwerden, Zyklus und Befund beantwortet die App selbst, ohne ein Sprachmodell zu fragen und ohne die Runde in dessen Verlauf zu geben. Hinweis und Nummern (`HelpLine`, antippbar) stehen zwischen Frage und Antwort, damit sie ohne Rollen zu sehen sind. Sie fehlen bei Antworten ohne Vorrang nur, wenn jedes Wort der Eingabe in `harmlessWords` oder `harmlessPhrases` steht, kein fremdes Zeichen und kein eigener Messwert mit Zahl dabei ist; stehen sie da, streicht die App aus ihren eigenen Antworten beruhigende Sätze; dem Sprachmodell sagt es der Auftrag, seine Antwort bleibt unverändert. Einzige Ausnahme ist die Zeile zu einem eingetragenen Getränk: `DrinkSentence` nimmt nur Sätze an, die ganz aus Menge und Getränk bestehen.

Sprachmodelle nehmen als Frage und Verlauf nur `OutgoingText`, und der entsteht nur in `CoachQuestion`. Bereitet die App eine Frage aus einem Hinweis vor (`CoachQuestion(about:dated:tags:)`), prüft der Typ den Zusammenhang darin (`Briefing.insight`) mit demselben Filter wie `CoachValues`. Ist der Eintrag nicht freigegeben, ist `outgoing` leer: Der feste Coach antwortet, und die Runde fehlt im Verlauf. Dasselbe gilt für alle Antworten des festen Coachs (`Message.isOwn`). Ändert sich eine Freigabe, beginnt das Gespräch neu.

Die Werte liegen auf dem iPhone und in dessen Sicherung, wie alle eigenen Daten. Ein angefangener Befund liegt in den Einstellungen der App (`UserDefaults`), bis er gesichert oder verworfen ist. Ein späterer Zugang für eine fremde KI braucht für Laborwerte eine eigene Freigabe.

## Zyklus

Der Zykluskalender ist freiwillig und fragt seine Apple-Health-Rechte selbst ab, sie stehen nicht in `HealthTypes`. Die Daten laufen getrennt von `DayRecord`: `HealthCycle` → `CycleData` → `CycleModel` → `ZyklusStand`. `UserCollections.cycle` hält nur, was Apple Health noch fehlt; eingetragen wird zuerst lokal, dann in Health. Widgets, Uhr, Mitteilungen, Coach und `Snapshot` kennen nichts davon: `Scripts/pruefe.sh` verbietet die Namen überall außer in einer festen Dateiliste (`guarded`, für eine weitere Datenart genügt ein weiterer Aufruf). Auch die Sammeltypen (`UserCollections`, `userData`, `model.data` als Ganzes) sind nur dort erlaubt. Zusätzlich trägt der UI-Test `testKanarie` auffällige Werte ein und verlangt, dass der Text für ein Sprachmodell gleich bleibt (`Kanarienprobe`, je Datenart eine Zeile). Die Regeln für das Sprachmodell verbieten allen gleich Aussagen zu fruchtbaren oder sicheren Tagen, Verhütung und Schwangerschaft, so verrät der Satz nicht, ob der Zyklus an ist.

Nach Apple Health reicht `CycleHandover` (`Rechnung/ZyklusSchreiben.swift`) die Einträge weiter, unter Linux gegen einen Ersatz getestet: vor jedem Eintrag frisch laden, bei einem Ladefehler nichts schreiben, für heute höchstens die aktuelle Uhrzeit schreiben (`min(12 Uhr, jetzt)`), bis zum Ende von morgen lesen und auf Tage bis heute begrenzen. Weicht das gespeicherte Merkmal „Periodenanfang“ eines eigenen Eintrags ab, wird er neu geschrieben, gelungen höchstens einmal je App-Lauf. In den ersten 60 Tagen des Ladefensters ändert sich kein Merkmal, weil fehlt, was davor lag. Jede neue Anbindung (Server, MCP, Export) braucht eine eigene Zustimmung.

## Aktionen und Änderungen

`ActionCatalog` nennt alles, was der Assistent oder eine eigene KI lesen und ändern kann, mit Schema und Regeln. Lesen (`ActionReader`), Rechnen einer Änderung (`ActionEngine`) und Export (`AreaExport`) sind reine Funktionen auf `ReadContext` und `EditContext`. Diese Typen kennen Laborwerte, Alter aus Blutwerten, Zyklus, Blutzucker, Blutdruck, Namen und Geburtsdatum nicht, ein Zugriff übersetzt also nicht. Gefüllt werden sie nur in `Fuellung.swift`; dort entsteht auch `CoachValues`, aus dem der Text für ein Sprachmodell kommt. Eigene Journal-Einträge gehen nur mit `JournalTag.isShared` hinaus, und nie, wenn ihr Name nach Zyklus oder Blutwerten klingt (`PrivateWords`).

Ausgeführt wird nur über `ActionRunner` im Modul `LichtstandAktionen`. Er kennt die App nur durch `ActionHost` (Speichern, Apple Health), deshalb laufen seine Tests ohne iPhone (`AblaufTests` im Kern). Reihenfolge: `running` sichern, ausführen, `applied` sichern. Nach einem Abbruch entscheidet der nächste Start anhand des Stands, ob die Änderung fertig ist, wiederholt oder nachgefragt wird. Neue Objekte tragen eine aus der Änderung abgeleitete Kennung, in Apple Health als `HKMetadataKeySyncIdentifier`, deshalb entsteht nichts doppelt. Mahlzeiten und Änderungen an Plänen warten immer auf den Nutzer, auch wenn eine KI sie mit `undo_change` zurücknehmen will. Der Knopf „Rückgängig“ wirkt sofort und rechnet mit dem ganzen Stand (`UndoContext`), eine KI sieht nur Freigegebenes. Im Verlauf steht dann „Von dir“ (`isByUser`), `source` bleibt die Quelle der ursprünglichen Änderung. Derselbe Aufruf mit derselben Kennung läuft nur einmal. Ob Apple Health eine Mahlzeit angenommen hat, merkt sich die Zeile im Verlauf (`mealsInHealth`), davon hängt das Löschen ab. Jede Änderung steht 180 Tage in `UserCollections.changes` und lässt sich 30 Tage lang zurücknehmen, mit Rückfrage, wenn der Nutzer das Objekt danach selbst geändert hat. Im Demo-Modus trifft alles nur das Beispiel.

`Vertrag/` hält fest, was App und Server voneinander wissen: Katalog, Bereiche, Übungen und Beispiele mit erfundenen Werten. `Scripts/vertrag.sh` erzeugt ihn, ein Test vergleicht ihn mit dem Code. Zu jeder Aktion steht dort auch die Form ihrer Antwort (`result`), der Server lässt nichts anderes durch. `ActionReader` prüft jede Antwort selbst dagegen und meldet sonst einen Fehler, damit kein Gespräch daran hängen bleibt. Die erste Nachricht eines Gesprächs baut `ChatOpening`: Stand, Übersicht als JSON, zuletzt die Frage.

## Übungskatalog

`ExerciseLibrary` liegt im Paket: die Grundübungen in `Daten/Uebungen.swift`, der Rest als Swift-Listen in `Daten/Uebungskatalog/`. IDs sind englisch und ändern sich nie. `ExerciseSearch` bereitet den Suchtext je Übung einmal vor und sucht in Name, Muskel, Gerät und ID, auch über Trennzeichen hinweg, in der Einzahl und über wenige Zweitnamen. Treffer am Wortanfang gehen vor Treffern mitten im Wort. Zur Uhr gehen nur die Übungen aus Routinen.

## Essen schätzen

Aus Text oder Foto entsteht ein `MealEstimate`, von Claude (eigener Schlüssel, eigene Zustimmung) oder nur aus Text vom Modell auf dem iPhone. `EstimateCheck` verwirft unmögliche Werte und nimmt, wo es passt, Nährwerte aus eigenen Lebensmitteln und der Grundliste. Eingetragen wird erst, was der Nutzer geprüft hat. Eigene Gerichte sind `Recipe`; eingetragen werden sie als normales `Food`.

## Wecker

Das iPhone ist die Absicherung. Der ganze Ablauf liegt im Rechenkern und ist dort mit nachgestellten Fehlern getestet: `PhoneWaker` gleicht die AlarmKit-Wecker mit `PhoneAlarm.wanted` ab, erst stellen, dann absagen. `WatchWaker` folgt auf der Uhr `WakeMachine`. `Wecker`, `AlarmKitDienst` und `WeckerUhr` verbinden sie nur mit iOS und watchOS.

- **Absagen:** Ein Termin fällt nur nach „Ich bin wach“ in der Uhr-App weg. Die Bestätigung geht einmal als direkte Nachricht hinaus und wird nie nachgereicht. Das iPhone ignoriert sie, wenn sie älter als 15 Sekunden ist oder nicht zum Termin gehört, und stoppt nie einen schlummernden Wecker. Bleibt die Antwort aus, sagt die Uhr „unklar“, weil auch nur die Antwort fehlen kann.
- **Ersatz:** Bis der bestätigte Termin vorbei ist, hält ein wöchentlicher Ersatzwecker den Wochentag besetzt.
- **Texte:** Jede Stelle zeigt nur, was `WakeDisplay` (iPhone) und `WatchWakeDisplay` (Uhr) sagen. „Klingelt“ steht dort nur, wenn iOS alle Wecker führt und die App vorher nicht abläuft. Ein Test geht dafür alle Zustände durch. Das gilt auch für die Karte „Heute Nacht“ (`WakeDisplay.tonight`): Der Schlafplan kennt nur die Weckzeit, `Scripts/pruefe.sh` lässt ihn deshalb nichts über den Wecker sagen. Wann es klingelt, steht immer mit Tag da (`WakeText.inline`). Die Ziffern ohne Tag liefert nur `WakeText.bareTime`. `Scripts/pruefe.sh` lässt sie nur in vier festen Zeilen zu und verbietet in den Dateien des Weckers die üblichen anderen Wege zu einer Uhrzeit (`Text.time`, `String(format:)`, `.formatted`, `DateFormatter`, `style: .time`, `.dateTime`, eingesetzte Stunden und Minuten). Texte, die über Mitternacht stehen bleiben können (Mitteilung, Warnkarte, Hinweis beim Start, Fehler nach dem Stellen), nennen den Wochentag statt „heute“ oder „morgen“ (`WakeText.lasting`). Alle anderen rechnen in `TimelineView(.everyMinute)`, auch das prüft `Scripts/pruefe.sh`.
- **Ausfall melden:** `WakeReport` entscheidet, wann eine Mitteilung hinausgeht und was die Uhr bekommt. Einen Ausfall melden beide erst nach einem Abgleich mit iOS, auch wenn er scheitert oder iOS 10 Sekunden lang nicht antwortet.
- **Start der App:** wartet nie auf AlarmKit. `PhoneWaker.follow` ist deshalb nicht `async`, der Abgleich läuft danach für sich.
- **Alles löschen:** wartet ebenfalls nie auf AlarmKit. `PhoneWaker.eraseAll` sichert einen leeren Stand, leert Widgets und Uhr und sagt erst dann die Wecker ab. Der leere Stand bleibt, bis iOS keinen Wecker mehr führt, so fällt auch ein verspätet gestellter weg.
- **Assistent:** Die Weckzeit bleibt ihm verborgen, auch der Umweg über die Bettzeit. Folgt der Plan dem Wecker (`TonightPlan.followsAlarm`), nennt er nur den Schlafbedarf und verweist auf die Schlafseite. Für alles, was nach außen geht, entfernt `Fuellung.swift` die Uhrzeiten des Plans und den geschätzten Energieverlauf. In `ShareableSleep.tonight` ist `times` dann `nil`, wer sie liest, muss das behandeln. Gesichert durch `Scripts/pruefe.sh` (auch für `LichtstandAktionen`, `ActionHost` und `Vertrag/`), den Test `kanarieWeckzeit` und die Probe `weckzeit` in `testKanarie`.
- **Stand:** Er liegt zusätzlich in `wecker-stand.json`, weil iOS die App für die Uhr ohne Oberfläche weckt. Im Demo-Modus bleibt der echte Wecker, wie er ist.
- **Bilder:** `-weckerprobe <zustand>` ersetzt AlarmKit im Simulator, die Zustände stehen in `WeckerProbe`. Was auf der Uhr ohne Scrollen zu sehen sein muss, trägt `staysVisible`: Liegt es außerhalb des Bildschirms, scheitert `Scripts/bilder.sh`.

## Prüfen im Simulator

`-pruefansicht <name>` öffnet eine Ansicht mit Beispieldaten, `-frisch` startet ohne Daten. Beides gibt es nur im Debug-Build und nur im Simulator. Eine neue Ansicht bekommt einen Fall in `Pruefansicht` und steht in den UI-Tests.

## Eigene Gestaltung

Eigener Name, eigenes Symbol, eigene Texte und Bilder. Keine Namen, Logos, Texte, Figuren oder Bilder anderer Gesundheits-Apps übernehmen.
- Nur dunkel: Graphit als Grund (`Theme.page`), Karten als mattes Glas mit heller Kante (`glassCard`, `rowCard`), Bedienelemente mit dem `glassEffect` von iOS 26. Die Übersicht liegt vor einem Himmel, der Wetter und Tageszeit zeigt (`SkyBackdrop`).
- Werte von 0 bis 100 sind Ringe mit Verlauf (`ScoreRing`), Bereiche sind Strichskalen (`TickGauge`, `TickBar`), Verläufe sind Linien mit üblichem Bereich.
- Farben nur aus `Theme`, Verläufe nur aus `Ramp`. Belastung, Erholung, Schlaf, Stress und Energie haben je eine feste Farbe. Knöpfe in Kopfleisten und der gewählte Bereich sind weiß, Mint (`Theme.accent`) markiert Schalter, Auswahl, Links und Kalender (in Formularen über `lichtForm`). Bedeutung immer zusätzlich als Wort. Die drei Ringe der Übersicht zeigen nur Zahl und Name: Ihre Farbe steht für den Bereich, die Einordnung steht auf der Detailseite und in VoiceOver.
- Nur Systemschrift. Icons nur SF Symbols, je Bereich überall dasselbe. Der Begleiter ist die Lichtkugel (`LightOrb`).
- Deutsch, du-Form, kurze Sätze. Zahlen und Zeiten über `Format`.

## Keine halben Funktionen

- Jeder sichtbare Knopf tut, was er sagt. Keine Platzhalter, kein „bald verfügbar“, keine leeren Closures, kein TODO.
- Jede Ansicht behandelt: lädt, keine Daten (mit Grund und nächstem Schritt, `EmptyNote`), Fehler.
- Fehlende Messwerte sind `nil` und werden als „–“ oder Leerzustand gezeigt, nie als 0.
- Antippbare Flächen mindestens 44 × 44 pt, VoiceOver-Beschriftung an Diagrammen und Symbolknöpfen, Dynamic Type ohne abgeschnittene Texte.
- Was nicht fertig wird, kommt nicht in die Oberfläche.
