import Foundation

/// Ein Absatz einer Antwort für die Anzeige, bei Aufzählungen ohne sein Zeichen am Anfang.
public struct AnswerLine: Sendable, Equatable {
    /// „•“ oder „1.“, `nil` bei gewöhnlichem Text.
    public let marker: String?
    public let text: String

    /// Mehrere gewöhnliche Zeilen hintereinander bleiben ein Absatz.
    public static func split(_ text: String) -> [AnswerLine] {
        var found: [AnswerLine] = [], open: [String] = []
        func close() {
            let paragraph = open.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !paragraph.isEmpty { found.append(AnswerLine(marker: nil, text: paragraph)) }
            open = []
        }
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard let space = trimmed.firstIndex(of: " "), let marker = marker(trimmed[..<space]) else {
                if trimmed.isEmpty { close() } else { open.append(line) }
                continue
            }
            close()
            found.append(AnswerLine(marker: marker, text: trimmed[space...].trimmingCharacters(in: .whitespaces)))
        }
        close()
        return found
    }

    /// „17. Juni“ am Zeilenanfang ist ein Datum, deshalb zählen nur einstellige Zahlen.
    private static func marker(_ start: Substring) -> String? {
        if ["-", "*", "•"].contains(start) { return "•" }
        return start.count == 2 && start.last == "." && start.first?.isASCII == true && start.first?.isNumber == true ? String(start) : nil
    }
}
