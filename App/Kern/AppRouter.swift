import Observation
import SwiftUI

/// Welche Hauptseite offen ist und welches Sheet darüber liegt.
@MainActor @Observable
final class AppRouter {
    enum Section: Hashable { case heute, tagebuch, training, koerper }
    enum Sheet: String, Identifiable { case schnellEintrag, falter, einstellungen; var id: String { rawValue } }
    var section: Section
    var sheet: Sheet?
    init(section: Section = .heute) { self.section = section }
}
