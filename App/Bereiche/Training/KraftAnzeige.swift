import ActivityKit
import Foundation
import LichtstandKit

/// Live-Aktivität des laufenden Krafttrainings auf Sperrbildschirm und Dynamic Island.
/// Hat der Nutzer Live-Aktivitäten ausgeschaltet, passiert nichts.
@MainActor
enum KraftAnzeige {
    private static var shown: KraftStand?
    /// Änderungen laufen nacheinander, damit keine ältere eine neuere überschreibt.
    private static var queue: Task<Void, Never>?

    private static func running(_ id: UUID) -> Activity<KraftAktivitaetAttribute>? {
        Activity<KraftAktivitaetAttribute>.activities.first {
            $0.attributes.sessionID == id && $0.activityState != .ended && $0.activityState != .dismissed
        }
    }

    /// Veraltet ist der Stand mit dem Pausenende. Dann wechselt die Ansicht von selbst, auch wenn die App schläft.
    private static func content(_ stand: KraftStand) -> ActivityContent<KraftStand> {
        ActivityContent(state: stand, staleDate: stand.rest?.upperBound)
    }

    /// Übernimmt eine Aktivität, die einen Neustart der App überlebt hat, oder beginnt eine neue.
    static func start(_ session: StrengthSession, stand: KraftStand) {
        end(except: session.id)
        if running(session.id) != nil { shown = nil; update(session.id, stand: stand); return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = KraftAktivitaetAttribute(sessionID: session.id, title: session.title, start: session.start)
        // Lehnt das System ab, etwa weil zu viele Aktivitäten laufen, geht das Training ohne Anzeige weiter.
        guard (try? Activity.request(attributes: attributes, content: content(stand), pushType: nil)) != nil else { return }
        shown = stand
    }

    static func update(_ id: UUID, stand: KraftStand) {
        guard stand != shown, let activity = running(id) else { return }
        shown = stand
        enqueue { await activity.update(content(stand)) }
    }

    /// Beendet alle Aktivitäten außer der zur offenen Einheit. `nil` beendet alle.
    static func end(except id: UUID?) {
        let old = Activity<KraftAktivitaetAttribute>.activities.filter { $0.attributes.sessionID != id }
        if id == nil { shown = nil }
        guard !old.isEmpty else { return }
        enqueue { for activity in old { await activity.end(nil, dismissalPolicy: .immediate) } }
    }

    private static func enqueue(_ work: @escaping @MainActor () async -> Void) {
        let previous = queue
        queue = Task { await previous?.value; await work() }
    }
}
