import Foundation

/// Adresse einer Seite aus dem Netz. Eine andere Form gibt es in der App nicht: Was hier nicht durchgeht, erscheint nirgends und lässt
/// sich nicht öffnen. Der Host steht in der Anzeige immer ganz da.
public struct WebAddress: Codable, Sendable, Hashable {
    public static let longest = 2048
    /// Die ganze Adresse, nur ASCII.
    public let text: String
    public let host: String
    public let url: URL

    /// `nil` bei allem außer einer schlichten `https`-Adresse: Zugangsdaten, Port, IP, Punycode, versteckte Zeichen, Umlaute im Host.
    public init?(_ raw: String) {
        let start = "https://"
        guard raw.utf8.count <= Self.longest, raw.lowercased().hasPrefix(start), !raw.unicodeScalars.contains(where: Self.isMisleading) else { return nil }
        let rest = raw.dropFirst(start.count), end = rest.firstIndex { "/?#".contains($0) } ?? rest.endIndex
        let name = rest[..<end].lowercased()
        guard Self.isPlain(host: name) else { return nil }
        var tail = ""
        for scalar in rest[end...].unicodeScalars {
            if scalar.isASCII { tail.unicodeScalars.append(scalar) } else { tail += String(scalar).utf8.map { String(format: "%%%02X", $0) }.joined() }
        }
        // Auch prozentkodiert lässt sich die Schreibrichtung umdrehen.
        guard let decoded = Self.decoded(tail), !decoded.unicodeScalars.contains(where: { $0 != " " && Self.isHidden($0) }) else { return nil }
        let whole = start + name + tail
        guard whole.utf8.count <= Self.longest, let url = URL(string: whole), url.scheme == "https", url.host == name, url.user == nil, url.password == nil, url.port == nil else { return nil }
        text = whole; host = name; self.url = url
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let address = Self(raw) else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Adresse nicht erlaubt")) }
        self = address
    }
    public func encode(to encoder: Encoder) throws { var container = encoder.singleValueContainer(); try container.encode(text) }

    /// Was hinter dem Host kommt, für die Anzeige gekürzt. Leer, wenn es nur die Startseite ist.
    public var shownPath: String {
        let path = text.dropFirst("https://".count + host.count)
        guard path != "/" else { return "" }
        return path.count > 60 ? path.prefix(59) + "…" : String(path)
    }

    /// Nur zum Zeichnen. Link und Vorlesen nehmen `url` und `host`.
    public var hostForDisplay: String { host.breakableAddress }
    public var pathForDisplay: String { shownPath.breakableAddress }

    /// Kein Leerzeichen, nichts Unsichtbares und nichts, was Browser anders lesen als Menschen.
    private static func isMisleading(_ scalar: Unicode.Scalar) -> Bool { scalar.properties.isWhitespace || isHidden(scalar) || "\\\"<>^`{|}".unicodeScalars.contains(scalar) }
    private static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .surrogate, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator: true
        default: scalar.properties.isVariationSelector || scalar.properties.isDefaultIgnorableCodePoint
        }
    }

    /// `nil` bei einem Prozentzeichen ohne zwei Hexziffern.
    private static func decoded(_ text: String) -> String? {
        var bytes: [UInt8] = [], rest = Array(text.utf8)[...]
        while let byte = rest.popFirst() {
            guard byte == 37 else { bytes.append(byte); continue }
            guard rest.count >= 2, let value = UInt8(String(decoding: rest.prefix(2), as: UTF8.self), radix: 16) else { return nil }
            bytes.append(value); rest = rest.dropFirst(2)
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static let homeOnly: Set<String> = ["local", "localhost", "internal", "lan", "home", "arpa"]
    private static func isPlain(host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard host.utf8.count <= 253, parts.count >= 2, let last = parts.last, last.utf8.count >= 2, last.utf8.allSatisfy({ (97...122).contains($0) }), !homeOnly.contains(String(last)) else { return false }
        return parts.allSatisfy { part in
            guard (1...63).contains(part.utf8.count), part.first != "-", part.last != "-", part.utf8.allSatisfy({ $0 == 45 || (48...57).contains($0) || (97...122).contains($0) }) else { return false }
            // „xn--…“ zeigt im Browser andere Zeichen, als hier dastehen.
            return !part.dropFirst(2).hasPrefix("--")
        }
    }
}

public extension String {
    /// Eine Adresse nur für die Anzeige, mit unsichtbaren Umbruchstellen: nach „/“, „.“, „-“ und jedem anderen
    /// Satzzeichen, mitten im Wort nur, wenn es allein länger als eine Zeile ist. Sonst stünde da „connect / ors“. Dazu gehört `Text.ganz`, das keinen Bindestrich setzt.
    /// Nie kopieren, öffnen oder vorlesen.
    var breakableAddress: String {
        var shown = "", part = ""
        func close() { shown += part.count > 12 ? part.map(String.init).joined(separator: "\u{200B}") : part; part = "" }
        for character in self {
            if character.isLetter || character.isNumber { part.append(character); continue }
            close(); shown.append(character); shown += "\u{200B}"
        }
        close()
        return shown
    }
}

/// Text von einer fremden Seite. Hier wird daraus reiner Text: ohne Bilder, Links, Adressen, Auszeichnung und Unsichtbares.
public enum WebText {
    public static func clean(_ raw: String, longest: Int) -> (text: String, isCut: Bool) {
        var scalars = String.UnicodeScalarView()
        for scalar in raw.unicodeScalars.prefix(longest * 2) {
            if scalar.properties.isWhitespace { scalars.append(" "); continue }
            switch scalar.properties.generalCategory {
            case .control, .format, .surrogate, .privateUse, .lineSeparator, .paragraphSeparator: continue
            default: if !scalar.properties.isVariationSelector { scalars.append(scalar) }
            }
        }
        var text = String(scalars)
        // Entfernen kann Neues zusammenschieben, deshalb mehrmals.
        for _ in 0..<5 {
            let before = text
            for (pattern, new) in rules { text = text.replacingOccurrences(of: pattern, with: new, options: [.regularExpression, .caseInsensitive]) }
            if text == before { break }
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let isCut = raw.unicodeScalars.count > longest * 2 || text.count > longest
        if text.count > longest { text = String(text.prefix(longest)).trimmingCharacters(in: .whitespacesAndNewlines) }
        return (text.contains { $0.isLetter || $0.isNumber } ? text : "", isCut)
    }

    private static let rules: [(String, String)] = [
        ("!\\[[^\\]\\[]*\\](\\([^()]*\\)|\\[[^\\]\\[]*\\])?", ""), ("\\[([^\\]\\[]*)\\](\\([^()]*\\)|\\[[^\\]\\[]*\\])", "$1"),
        ("</?[a-z!][^<>]*>", ""), ("(\\b[a-z][a-z0-9+.-]*://|\\bwww\\.|\\b(mailto|tel|sms|javascript|data):(?=\\S))[^\\s)\\]»“”\"]*", ""),
        ("\\*\\*|__|`+", ""), ("^ *#{1,6} +", ""), ("^ *[-*+] +", "• "),
        ("\\( *\\)|\\[ *\\]", ""), (" +([.,;:!?])", "$1"), (" {2,}", " "),
    ]
}

/// Eine Seite, auf die sich das Ergebnis beruft.
public struct WebSource: Codable, Sendable, Equatable {
    public static let longestTitle = 200
    public let title: String, address: WebAddress
    /// Ohne Titel steht der Host da.
    public init(title: String?, address: WebAddress) {
        let clean = WebText.clean(title ?? "", longest: Self.longestTitle).text
        self.title = clean.isEmpty ? address.host : clean; self.address = address
    }
}

/// Was eine Recherche im Netz ergab. Ohne Text oder ohne Quelle gibt es kein Ergebnis. Fremder Text: Er wird nur gezeigt und kommt in
/// keine Anfrage, deshalb liegt er nie in den Teilen einer Antwort.
public struct WebFindings: Codable, Sendable, Equatable {
    public static let mostSources = 5, mostParagraphs = 20, longestParagraph = 1500
    public let paragraphs: [String], sources: [WebSource], isCut: Bool
    /// So viele Quellen erscheinen nicht, weil ihre Adresse nicht erlaubt ist. Der Text kann sich trotzdem auf sie stützen.
    public let hidden: Int

    public init?(paragraphs raw: [String], sources all: [WebSource], hidden: Int = 0, isCut wasCut: Bool = false) {
        let clean = raw.prefix(Self.mostParagraphs).map { WebText.clean($0, longest: Self.longestParagraph) }
        paragraphs = clean.map(\.text).filter { !$0.isEmpty }
        var seen: Set<WebAddress> = []
        let unique = all.filter { seen.insert($0.address).inserted }
        sources = Array(unique.prefix(Self.mostSources)); self.hidden = max(0, hidden)
        isCut = wasCut || raw.count > Self.mostParagraphs || unique.count > Self.mostSources || clean.contains(where: \.isCut)
        guard !paragraphs.isEmpty, !sources.isEmpty else { return nil }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let found = Self(paragraphs: try c.decode([String].self, forKey: .paragraphs), sources: try c.decode([WebSource].self, forKey: .sources), hidden: try c.decodeIfPresent(Int.self, forKey: .hidden) ?? 0, isCut: try c.decode(Bool.self, forKey: .isCut))
        else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Kein Ergebnis ohne Quelle")) }
        self = found
    }
}
