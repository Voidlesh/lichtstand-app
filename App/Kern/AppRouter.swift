import LichtstandAktionen
import LichtstandKit
import Observation
import SwiftUI

/// Welche Hauptseite offen ist und welches Sheet darüber liegt.
@MainActor @Observable
final class AppRouter {
    enum Section: Hashable { case heute, tagebuch, training, koerper }
    enum Sheet: String, Identifiable { case schnellEintrag, assistent, einstellungen, aenderungen; var id: String { rawValue } }
    var section: Section
    var sheet: Sheet?
    /// Frage, mit der das Gespräch beginnt. Der Assistent nimmt sie heraus, sobald er offen ist.
    var question: CoachQuestion?
    /// Die Frage gehört in ein eigenes Gespräch.
    var startsNewTalk = false
    /// Check-in, den der Assistent öffnet, sobald er zu sehen ist.
    var checkIn: CheckInNotice.Target?
    /// Karte vom Assistenten, zu der die Frage gehört.
    var card: AssistantCard?
    init(section: Section = .heute) { self.section = section }

    /// Öffnet das Gespräch, auf Wunsch gleich mit einer Frage.
    func ask(_ question: CoachQuestion? = nil, inNewTalk: Bool = false) { startsNewTalk = inNewTalk; self.question = question; sheet = .assistent }
    func open(_ target: CheckInNotice.Target) { checkIn = target; sheet = .assistent }
    /// Immer in einem eigenen Gespräch.
    func ask(about card: AssistantCard) { self.card = card; sheet = .assistent }
}
