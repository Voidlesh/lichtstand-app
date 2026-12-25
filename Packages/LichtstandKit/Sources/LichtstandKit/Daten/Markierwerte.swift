import Foundation

/// Auffällige Zahlen für die Kanarienprobe: Steht eine davon in einem Text für ein Sprachmodell, ist ein geschützter Wert hinausgegangen.
/// Acht Ziffern, weil kurze wie 777 zufällig in Kennungen („2777de20“) und Summen („2777 kcal“) stehen. Der Test `kanarieAnAnderenTagen` prüft das.
public enum CanaryValue: Int, CaseIterable, Sendable {
    /// Blutdruck und Blutzucker.
    case blood = 77_712_345
    /// Laborwerte.
    case lab = 88_823_456

    public var value: Double { Double(rawValue) }
    /// So könnte die Zahl in einem Text stehen: am Stück, mit Punkten oder mit Kommas.
    public var words: [String] {
        let digits = String(rawValue)
        return [digits] + [".", ","].map { [digits.prefix(2), digits.dropFirst(2).prefix(3), digits.suffix(3)].joined(separator: $0) }
    }
}
