import Foundation
import LichtstandKit
import LichtstandUI

/// Alle Texte des Zykluskalenders. Zukunft und Hälften sind immer Schätzungen.
enum ZyklusText {
    static let footnote = "Alle Angaben zur Zukunft und zu den Zyklushälften sind Schätzungen. Sie eignen sich nicht zur Verhütung und nicht, um fruchtbare Tage zu bestimmen."
    static let foreign = "Dieser Eintrag stammt aus einer anderen App. Löschen kannst du ihn in Apple Health."
    static let localOnly = "Deine Einträge liegen nur in Lichtstand. Mit deiner Erlaubnis kommen sie nach Apple Health."
    static let offNote = "Ausschalten blendet den Zyklus überall aus. Gelöscht wird dabei nichts, weder in Apple Health noch in Lichtstand."
    static let estimateNote = "Schalte das aus, wenn du hormonell verhütest, schwanger bist oder stillst. Dann passt die Schätzung nicht. Steht es in Apple Health, pausiert sie von selbst."
    static let exportNote = "Zyklusdaten aus Apple Health sind nicht dabei, nur Einträge, die dort noch fehlen."

    static let intro = "Trage deine Periode ein und sieh, wann die nächste ungefähr beginnt. Du siehst auch, wie sich Temperatur, Puls und Herzfrequenzvariabilität in deinem Zyklus ändern."
    static let points = [
        "Einträge liegen in Apple Health. Lichtstand liest dort auch Einträge anderer Apps.",
        "Apple Health fragt dich gleich nach Periode, Zwischenblutung, Schwangerschaft, Stillzeit und Verhütung. Die letzten drei braucht Lichtstand nur, um dann nichts zu schätzen.",
        "Der Coach bekommt nichts davon. Widgets, Mitteilungen und Uhr zeigen nichts vom Zyklus.",
        "Alles ist eine Schätzung. Sie eignet sich nicht zur Verhütung und ersetzt keine ärztliche Untersuchung.",
    ]

    static func title(_ mark: CycleMark) -> String {
        switch mark {
        case .light: "Leicht"
        case .medium: "Mittel"
        case .heavy: "Stark"
        case .unspecified: "Ohne Angabe"
        case .spotting: "Zwischenblutung"
        }
    }

    static func symbol(_ mark: CycleMark) -> String {
        switch mark {
        case .light: "drop"
        case .medium: "drop.halffull"
        case .heavy: "drop.fill"
        case .unspecified: "questionmark"
        case .spotting: "circle.dotted"
        }
    }

    static func spoken(_ mark: CycleMark) -> String {
        switch mark {
        case .light: "Periode, leicht"
        case .medium: "Periode, mittel"
        case .heavy: "Periode, stark"
        case .unspecified: "Periode, ohne Angabe zur Stärke"
        case .spotting: "Zwischenblutung"
        }
    }

    static let planned = "Periode könnte beginnen, geschätzt"
    static let empty = "ohne Eintrag"

    /// „Zyklustag 21 · wahrscheinlich zweite Hälfte“. In der Mitte nur der Zyklustag: Kein Satz deutet ein Zeitfenster an.
    static func dayLine(_ report: CycleReport, _ day: DayKey) -> String? {
        guard let number = report.cycleDay(day) else { return nil }
        let base = "Zyklustag \(number)"
        switch report.phase(day) {
        case .period: return "\(base) · Periode"
        case .first: return "\(base) · wahrscheinlich erste Hälfte"
        case .second: return "\(base) · wahrscheinlich zweite Hälfte"
        case .middle, nil: return base
        }
    }

    /// „24. bis 28. Juni“ oder „28. Juni bis 2. Juli“.
    static func span(_ first: DayKey, _ last: DayKey) -> String {
        first.month == last.month && first.year == last.year ? "\(first.day). bis \(KoerperText.date(last))" : "\(KoerperText.date(first)) bis \(KoerperText.date(last))"
    }

    static func month(_ day: DayKey) -> String {
        day.start().formatted(Date.FormatStyle(locale: KoerperText.german).month(.wide).year())
    }

    // MARK: Stand

    static func state(_ report: CycleReport) -> (title: String, text: String) {
        let counted = report.cycles.filter { $0.use == .counted }.count
        switch report.state {
        case .estimated(let estimate):
            return ("Nächste Periode etwa \(span(estimate.earliest, estimate.latest))",
                    "Geschätzt aus deinen letzten \(counted) Zyklen, im Mittel \(estimate.length) Tage. Sie kann auch früher oder später beginnen.")
        case .late(let estimate):
            return ("Später als geschätzt",
                    "Die Schätzung reichte bis \(KoerperText.date(estimate.latest)). Zyklen schwanken. Trage den ersten Tag ein, sobald deine Periode beginnt.")
        case .collecting(let missing):
            let rest = missing == 1 ? "Es fehlt noch einer." : "Es fehlen noch \(missing)."
            return ("Noch keine Schätzung", "Dafür braucht Lichtstand drei abgeschlossene Zyklen. \(rest) Du kannst frühere Perioden im Kalender nachtragen.")
        case .irregular(let shortest, let longest):
            return ("Zu unterschiedlich für eine Schätzung",
                    "Deine letzten Zyklen dauerten \(shortest) bis \(longest) Tage. Fehlt vielleicht ein Eintrag? Sind deine Zyklen neu so unregelmäßig, sprich darüber in der Arztpraxis.")
        case .stale(let day):
            return ("Schätzung pausiert",
                    "Der letzte eingetragene Beginn ist \(day - 1) Tage her. Trage fehlende Perioden nach. Bleibt deine Periode ungewohnt lange aus, sprich in der Arztpraxis darüber.")
        case .paused:
            return ("Schätzung pausiert",
                    "In Apple Health steht etwas, das den Zyklus verändert, etwa hormonelle Verhütung, Schwangerschaft oder Stillzeit. Eintragen kannst du weiter.")
        case .off:
            return ("Schätzung ist aus", "Eintragen kannst du weiter. Einschalten kannst du sie unter „Zyklus einstellen“.")
        case .empty:
            return ("Noch keine Periode eingetragen",
                    "Tippe im Kalender auf den ersten Tag deiner letzten Periode und wähle die Stärke. Stehen in Apple Health schon Einträge, prüfe dort, ob Lichtstand sie lesen darf.")
        }
    }

    /// Zweite Zeile der Kapsel auf Übersicht und Biologie.
    static func capsule(_ report: CycleReport) -> String {
        let number = report.cycleDay(report.today)
        switch report.state {
        case .empty: return "Noch keine Einträge"
        case .late: return "Später als geschätzt"
        case .paused, .stale: return "Schätzung pausiert"
        case .estimated(let estimate):
            return [number.map { "Tag \($0)" }, "Periode ab etwa \(KoerperText.date(estimate.earliest))"].compactMap { $0 }.joined(separator: " · ")
        case .off, .collecting, .irregular: return number.map { "Tag \($0)" } ?? "Noch keine Einträge"
        }
    }

    // MARK: Werte im Vergleich

    static func name(_ kind: VitalReport.Kind) -> String {
        switch kind {
        case .wristTemperature: "Handgelenktemperatur"
        case .restingHeartRate: "Ruhepuls"
        case .hrv: "Variabilität (HRV)"
        case .respiratoryRate, .oxygenSaturation, .sleepDuration: kind.title
        }
    }

    static func difference(_ value: Double, _ kind: VitalReport.Kind) -> String {
        let (digits, unit): (Int, String) = switch kind {
        case .wristTemperature: (1, "°C")
        case .restingHeartRate: (0, "S/min")
        default: (0, "ms")
        }
        guard abs(value) >= (digits == 1 ? 0.05 : 0.5) else { return "kaum Unterschied" }
        return "\(Format.signed(value, digits: digits)) \(unit)"
    }
}
