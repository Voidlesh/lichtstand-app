/// Wohin das Gespräch nach dem Absenden rollt.
public enum ChatScroll: Equatable, Sendable {
    /// Die Frage steht oben, die Hilfe passt darunter.
    case question
    /// Beides passt nicht zugleich, dann geht die Hilfe vor.
    case help

    /// `gaps`: Abstände um Frage und Hilfe. `help` ist `nil`, wenn es unter der Frage keine gibt.
    public static func target(visible: Double, question: Double, help: Double?, gaps: Double) -> ChatScroll {
        guard let help, help > visible - question - gaps else { return .question }
        return .help
    }

    /// Gemessene Höhe in ganzen Punkten. Schwankt sie um weniger als einen Punkt, bleibt die alte, sonst gälte 411,99 nach 412 als neue Lage.
    public static func height(_ measured: Double, after old: Double) -> Double {
        abs(measured - old) < 1 ? old : measured.rounded()
    }

    /// Wie oft in einer Runde (Frage mit Antwort) gerollt wird. Danach bleibt das Gespräch stehen, auch wenn sich die Lage immer weiter ändert.
    /// Nur Vorsicht: Beobachtet wurde ein endloses Rollen nie, gemessen wurde immer genau ein Mal.
    public struct Round: Equatable, Sendable {
        public static let limit = 10
        public private(set) var count = 0
        private var turn = "", isSettled = false
        public init() {}

        public func isOpen(_ turn: String) -> Bool { turn != self.turn || (!isSettled && count < Self.limit) }
        /// Zählt mit. `false`: nicht mehr rollen.
        public mutating func roll(_ turn: String) -> Bool {
            guard isOpen(turn) else { return false }
            if turn != self.turn { self = Round(); self.turn = turn }
            count += 1
            return true
        }
        /// Zur Ruhe gekommen, oder der Nutzer rollt selbst.
        public mutating func settle(_ turn: String) {
            if turn != self.turn { self = Round(); self.turn = turn }
            isSettled = true
        }
    }
}
