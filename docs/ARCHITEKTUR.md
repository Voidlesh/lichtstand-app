# Architektur

Lichtstand ist eine eigenständige iPhone- und Apple-Watch-App (iOS 26, watchOS 26, Swift, SwiftUI). Sie liest Apple Health, rechnet alles auf dem Gerät und braucht weder Konto noch Server noch bezahltes Entwicklerkonto.

## Schichten

| Ordner | Aufgabe | darf benutzen |
|---|---|---|
| `Packages/LichtstandKit/Sources/LichtstandKit` | Datentypen und alle Berechnungen, reines Foundation, läuft unter Linux | nichts |
| `…/LichtstandUI` | Farben, Schrift, gemeinsame Bausteine | Kit |
| `…/LichtstandHealth` | HealthKit lesen und schreiben (iPhone und Watch) | Kit |
| `App/` | iPhone-App: `Kern/` (Zustand, Speicher, Dienste), `Bereiche/<Name>/` (Oberflächen) | alles oben |
| `Watch/` | Watch-App | alles oben |
| `Widgets/`, `WatchWidgets/`, `WidgetsGemeinsam/`, `WidgetsAnsichten/`, `KomplikationAnsichten/` | Widgets und Komplikationen; der gemeinsame Teil liegt in beiden Targets, die Ansichten zusätzlich in den UI-Tests, die sie zeichnen; lesen nur den `Snapshot` aus der App Group | Kit, UI |

Datenfluss: HealthKit → `DayRecord` je Tag → `Engine.run(EngineInput)` → `EngineOutput` → `AppModel` → Oberfläche. Oberflächen rechnen nichts selbst.

Zugriff auf Apple Health: `AppModel.needsHealthAccess` ist wahr, solange iOS noch nicht gefragt hat, `requestHealthAccess()` zeigt den Dialog. Ohne Zugriff lädt die App normal, nur ohne Messwerte. Getränke und Gewicht liegen dann in `UserCollections.localValues` und ziehen beim nächsten Laden nach Apple Health um, sobald es sie annimmt. Verweigerte Leserechte meldet iOS nicht, die Werte fehlen einfach.

## Eigene Gestaltung

Eigenes Aussehen, eigener Name, eigene Texte. Keine Namen, Texte, Figuren, Farben oder Bilder anderer Gesundheits-Apps übernehmen.
- Dunkles, ruhiges Glas-Design mit dem nativen `glassEffect` von iOS 26. Grundform ist das Bogenfenster (`LightWindow`): Der Wert steht als Lichtstand darin. Keine Kreisringe für Scores.
- Farben nur aus `Theme`. Belastung = `Theme.load`, Erholung = `Theme.recovery`, Schlaf = `Theme.sleep`. Bedeutung nur über `Theme.good` und `Theme.attention`, immer zusätzlich als Wort.
- Titel und große Zahlen in der Serifenschrift (`.pageTitle`, `.sectionTitle`, `.figure(…)`), alles andere Systemschrift.
- Icons nur SF Symbols. Begleiter ist der Falter (`MothMark`).
- Deutsch, du-Form, kurze Sätze. Zahlen und Zeiten über `Format`.

## Keine halben Funktionen

- Jeder sichtbare Knopf tut, was er sagt. Keine Platzhalter, kein „bald verfügbar“, keine leeren Closures, kein TODO.
- Jede Ansicht behandelt: lädt, keine Daten (mit Grund und nächstem Schritt, `EmptyNote`), Fehler.
- Fehlende Messwerte sind `nil` und werden als „–“ oder Leerzustand gezeigt, nie als 0.
- Antippbare Flächen mindestens 44 × 44 pt, VoiceOver-Beschriftung an Diagrammen und Symbolknöpfen, Dynamic Type ohne abgeschnittene Texte.
- Was nicht fertig wird, kommt nicht in die Oberfläche.
