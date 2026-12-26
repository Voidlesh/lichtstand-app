#if DEBUG
import Foundation
import UIKit

/// Rufe eines Bedientests an die laufende App. So hängt kein Test davon ab, wie schnell der Mac ist.
enum Zuruf {
    private static let lock = NSLock()
    private static var shift: TimeInterval = 0
    /// So weit ist die Uhr der Gespräche seit dem Start vorgestellt.
    static var clockShift: TimeInterval { lock.withLock { shift } }

    private static var isCalendarFixed = false
    /// Der nachgestellte Kalender nimmt wieder Einträge an.
    static var fixesCalendar: Bool { lock.withLock { isCalendarFixed } }

    /// `lichtstand.kalender.geht`: Das Eintragen scheitert ab jetzt nicht mehr. `lichtstand.uhr.vor`: Die Uhr der Gespräche springt eine Viertelstunde vor. `lichtstand.bewegungen`: Die App nennt, was sich gerade bewegt.
    static let listens: Void = {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            Zuruf.lock.withLock { Zuruf.shift += 15 * 60 }
        }, "lichtstand.uhr.vor" as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            Zuruf.lock.withLock { Zuruf.isCalendarFixed = true }
        }, "lichtstand.kalender.geht" as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            Task { @MainActor in Bewegungsmelder.show() }
        }, "lichtstand.bewegungen" as CFString, nil, .deliverImmediately)
        for halt in Halt.allCases {
            CFNotificationCenterAddObserver(center, nil, { _, _, name, _, _ in
                if let name { Halt.called(name.rawValue as String) }
            }, halt.name as CFString, nil, .deliverImmediately)
        }
    }()
}

/// Hält Nachgestelltes fest, bis der Test mit `Bediener.release` ruft. Eine feste Dauer wäre eine Wette darauf, wie schnell der Mac bedient.
/// Dieselbe Liste steht in `UITests/Hilfen.swift`, `Scripts/pruefe.sh` vergleicht beide.
enum Halt: String, CaseIterable, Sendable {
    /// Der Rest der Antwort, das Ergebnis der Suche, jedes Rechnen und jedes Zurücknehmen mit `-angehalten`.
    case antwort, suche, rechnen, zuruecknehmen
    /// Die fremde KI meldet sich mit dem Code, das Netz kommt wieder, die KI zieht ihren Vorschlag zurück.
    case ki, netz, rueckzug
    /// Eine Meldung, die sonst nach ein paar Sekunden von selbst verschwindet, siehe `Kurzmeldung`.
    case meldung

    var name: String { "lichtstand.weiter.\(rawValue)" }
    private static let lock = NSLock()
    private static var waiting: [Halt: Set<UUID>] = [:]
    private static var early: Set<Halt> = []

    static func called(_ name: String) { allCases.first { $0.name == name }?.release(isKept: true) }

    /// Lässt alles durch, was gerade wartet. `isKept`: Wartet noch nichts, gilt der Ruf für das Nächste. Beim Rechnen nicht, dort ruft der Test, bis die Werte da sind.
    func release(isKept: Bool) {
        Self.lock.withLock {
            if Self.waiting[self]?.isEmpty == false { Self.waiting[self] = [] } else if isKept, self != .rechnen { Self.early.insert(self) }
        }
    }
    /// Für Fragen, die immer wieder kommen: ob inzwischen gerufen wurde. Jeder Ruf zählt einmal.
    func take() -> Bool { Self.lock.withLock { Self.early.remove(self) != nil } }

    /// `goesOn`: Wird es falsch, endet das Warten auch ohne Ruf.
    func wait(while goesOn: () -> Bool = { true }) async {
        let id = UUID()
        let isFree = Self.lock.withLock { () -> Bool in
            if Self.early.remove(self) != nil { return true }
            Self.waiting[self, default: []].insert(id)
            return false
        }
        guard !isFree else { return }
        while goesOn(), !Task.isCancelled, Self.lock.withLock({ Self.waiting[self]?.contains(id) == true }) { try? await Task.sleep(for: .milliseconds(100)) }
        Self.lock.withLock { _ = Self.waiting[self]?.remove(id) }
    }
}

/// Kommt die App in einem Bedientest nicht zur Ruhe oder geht ein Tipp verloren, nennt der Melder jede laufende Animation und jede rollende Fläche.
/// Vor dem Ruf gibt es ihn nicht, damit das Messen nichts zeichnet und keinen Tipp abfängt.
@MainActor
enum Bewegungsmelder {
    private static var window: UIWindow?

    static func show() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first else { return }
        let text = report(scenes.flatMap(\.windows).filter { $0 !== window })
        // Ein eigenes Fenster: Hinter einem offenen Blatt sieht ein Test sonst nichts.
        let new = UIWindow(windowScene: scene)
        new.frame = CGRect(x: 0, y: 0, width: 1, height: 1); new.windowLevel = .alert + 1; new.isUserInteractionEnabled = false
        let field = UIView(frame: new.bounds)
        field.isAccessibilityElement = true; field.accessibilityIdentifier = "bewegungen"; field.accessibilityLabel = text
        new.addSubview(field); new.isHidden = false
        window = new
        Task {
            try? await Task.sleep(for: .seconds(20))
            if window === new { new.isHidden = true; window = nil }
        }
    }

    private static func report(_ windows: [UIWindow]) -> String {
        var lines: [String] = []
        for window in windows {
            collect(window.layer, isHidden: window.isHidden, into: &lines)
            scrolling(window, into: &lines)
        }
        let known = Set(lines)
        return known.isEmpty ? "nichts bewegt sich" : known.sorted().prefix(25).joined(separator: " | ")
    }

    private static func collect(_ layer: CALayer, isHidden: Bool, into lines: inout [String]) {
        let isGone = isHidden || layer.isHidden || layer.opacity == 0
        for key in layer.animationKeys() ?? [] {
            guard let animation = layer.animation(forKey: key) else { continue }
            let owner = layer.delegate.map { String(describing: type(of: $0)) } ?? String(describing: type(of: layer))
            let path = (animation as? CAPropertyAnimation)?.keyPath ?? key
            let age = animation.beginTime > 0 ? CACurrentMediaTime() - animation.beginTime : 0
            var line = "\(owner).\(path) \(String(format: "%.1f", animation.duration)) s"
            line += " mal \(animation.repeatCount), seit \(Int(age)) s"
            if isGone { line += ", verborgen" }
            lines.append(line)
        }
        for child in layer.sublayers ?? [] { collect(child, isHidden: isGone, into: &lines) }
    }

    private static func scrolling(_ view: UIView, into lines: inout [String]) {
        if let scroll = view as? UIScrollView {
            let states = [(scroll.isTracking, "berührt"), (scroll.isDragging, "gezogen"), (scroll.isDecelerating, "rollt aus")]
            let active = states.filter { $0.0 }.map { $0.1 }
            if !active.isEmpty { lines.append("\(String(describing: type(of: scroll))) \(active.joined(separator: ", "))") }
        }
        for child in view.subviews { scrolling(child, into: &lines) }
    }
}
#endif
