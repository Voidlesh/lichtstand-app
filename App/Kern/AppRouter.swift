import LichtstandAktionen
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
    init(section: Section = .heute) { self.section = section }

    /// Öffnet das Gespräch, auf Wunsch gleich mit einer Frage.
    func ask(_ question: CoachQuestion? = nil, inNewTalk: Bool = false) { startsNewTalk = inNewTalk; self.question = question; sheet = .assistent }
}
