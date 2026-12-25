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
    /// Reihenfolge der Blätter. Von außen öffnet `show`, das gilt auch, während noch eines schließt.
    private var flow = SheetFlow<Sheet>()
    var sheet: Sheet? {
        get { flow.sheet }
        set { flow.sheet = newValue }
    }
    /// Kommt, sobald das offene Blatt zu ist.
    var next: Sheet? { flow.next }
    /// Frage, mit der das Gespräch beginnt. Der Assistent nimmt sie heraus, sobald er offen ist.
    var question: CoachQuestion?
    /// Die Frage gehört in ein eigenes Gespräch.
    var startsNewTalk = false
    /// Check-in, den der Assistent öffnet, sobald er zu sehen ist.
    var checkIn: CheckInNotice.Target?
    /// Karte vom Assistenten, zu der die Frage gehört.
    var card: AssistantCard?
    init(section: Section = .heute) { self.section = section }

    /// Schließt erst jedes offene Blatt. Über einem zweiten Blatt ginge auf der Planseite kein Menü auf: iOS baut das untere dabei neu,
    /// die Seite darüber beginnt von vorn und schließt, was sie gerade geöffnet hat.
    /// Aus dem Gespräch geöffnet, geht es danach dort weiter.
    func openAlone(_ wanted: Sheet) {
        var origin: Sheet?
        if case .assistent = sheet { origin = .assistent }
        flow.openAlone(wanted, returningTo: origin)
    }
    /// Ein Blatt ist ganz zu. Jetzt kommt das gewünschte, danach das Gespräch, aus dem es kam.
    func closed() { flow.closed() }
    func show(_ wanted: Sheet) { flow.show(wanted) }

    /// Öffnet das Gespräch, auf Wunsch gleich mit einer Frage.
    func ask(_ question: CoachQuestion? = nil, inNewTalk: Bool = false) { startsNewTalk = inNewTalk; self.question = question; show(.assistent) }
    func open(_ target: CheckInNotice.Target) { checkIn = target; show(.assistent) }
    /// Immer in einem eigenen Gespräch.
    func ask(about card: AssistantCard) { self.card = card; show(.assistent) }
}
