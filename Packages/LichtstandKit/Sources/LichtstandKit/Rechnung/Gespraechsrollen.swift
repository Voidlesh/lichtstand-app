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
}
