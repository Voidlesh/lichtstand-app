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

    /// Was von einem zusammengehörenden Stück zu sehen sein muss, etwa einem Satz mit seinen Knöpfen.
    public enum Piece: Equatable, Sendable {
        /// Die Frage steht oben, alles darunter passt.
        case everything
        /// Das ganze Stück, dafür rutscht weg, was davor steht.
        case whole
        /// Selbst das Stück ist höher als der Platz, dann zählt sein Anfang.
        case start
    }

    /// `above`: alles zwischen dem oberen Rand und dem Stück, mit Abständen.
    public static func piece(visible: Double, above: Double, height: Double) -> Piece {
        if height > visible { return .start }
        return above + height > visible ? .whole : .everything
    }

    /// Welcher Punkt des Feldes (0 oben, 1 unten) auf denselben Punkt des sichtbaren Bereichs gehört, damit die Zeile mit der Schreibmarke ganz zu sehen ist.
    /// `nil`: Das ganze Feld passt. `lineEnd`: untere Kante der Zeile im Feld, `edge`: Abstand darunter.
    public static func anchor(visible: Double, field: Double, lineEnd: Double, edge: Double) -> Double? {
        guard visible > 0, field > visible else { return nil }
        return min(max(lineEnd + edge - visible, 0) / (field - visible), 1)
    }

    /// Lehnt Claude eine Frage ab, kann es um etwas Ernstes gehen: Passen Hinweis und Fehlerkarte nicht zusammen ins Bild, geht der Hinweis vor.
    /// Bei jedem anderen Fehler zählt die Karte, dort steht der einzige Weg weiter.
    public static func putsHelpFirst(isRefused: Bool, visible: Double, help: Double, card: Double, gap: Double) -> Bool {
        isRefused && help > 0 && help + gap + card > visible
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
        private var turn = "", isSettled = false, isLeft = false
        /// Die Tastatur nahm Platz weg, deshalb zählt jetzt der Notrufhinweis der letzten Antwort.
        public private(set) var isAgain = false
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
        /// Der Nutzer hat selbst eine Stelle gewählt. Sie bleibt bis zur nächsten Runde.
        public mutating func leave(_ turn: String) { settle(turn); isLeft = true }
        /// Die Tastatur ist aufgegangen oder höher geworden: noch einmal rollen, außer der Nutzer hat selbst gerollt.
        public mutating func reopen(_ turn: String) {
            if turn != self.turn { self = Round(); self.turn = turn }
            guard !isLeft else { return }
            if isSettled { isSettled = false; count = 0 }
            isAgain = true
        }
        /// Die Tastatur geht zu. Ein Rollen, das nur ihr galt, fällt weg, damit dabei nichts springt.
        public mutating func close(_ turn: String) { if turn == self.turn, isAgain { isSettled = true } }
    }
}
