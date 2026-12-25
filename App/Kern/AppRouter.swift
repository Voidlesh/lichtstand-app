import Foundation
import LichtstandAktionen
import LichtstandKit
import Observation
import SwiftUI

/// Welche Hauptseite offen ist und welches Sheet darüber liegt.
@MainActor @Observable
final class AppRouter {
    enum Section: Hashable { case heute, tagebuch, training, koerper }
    enum Sheet: Identifiable {
        case schnellEintrag, assistent, einstellungen, aenderungen, plan(UUID), routine(Routine)
        var id: String {
            switch self {
            case .schnellEintrag: "schnellEintrag"
            case .assistent: "assistent"
            case .einstellungen: "einstellungen"
            case .aenderungen: "aenderungen"
            case .plan(let id): "plan \(id)"
            case .routine(let routine): "routine \(routine.id)"
            }
        }
    }
    var section: Section
    var sheet: Sheet?
    /// Kommt, sobald das offene Blatt zu ist.
    private(set) var next: Sheet?
    /// Aus dem Gespräch geöffnet: Danach geht es dort weiter.
    private var returnsToTalk = false
    /// Frage, mit der das Gespräch beginnt. Der Assistent nimmt sie heraus, sobald er offen ist.
    var question: CoachQuestion?
    /// Die Frage gehört in ein eigenes Gespräch.
    var startsNewTalk = false
    init(section: Section = .heute) { self.section = section }

    /// Schließt erst jedes offene Blatt. Über einem zweiten Blatt ginge auf der Planseite kein Menü auf: iOS baut das untere dabei neu,
    /// die Seite darüber beginnt von vorn und schließt, was sie gerade geöffnet hat.
    func openAlone(_ wanted: Sheet) {
        if case .assistent = sheet { returnsToTalk = true } else { returnsToTalk = false }
        next = wanted; sheet = nil
    }
    /// Ein Blatt ist ganz zu. Jetzt kommt das gewünschte, danach das Gespräch, aus dem es kam.
    func closed() {
        // Etwas anderes ist schon offen, etwa nach einem Tipp auf eine Mitteilung.
        guard sheet == nil else { next = nil; returnsToTalk = false; return }
        if let next { self.next = nil; sheet = next } else if returnsToTalk { returnsToTalk = false; sheet = .assistent }
    }

    /// Öffnet das Gespräch, auf Wunsch gleich mit einer Frage.
    func ask(_ question: CoachQuestion? = nil, inNewTalk: Bool = false) { startsNewTalk = inNewTalk; self.question = question; sheet = .assistent }
}
