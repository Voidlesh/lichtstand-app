import Foundation
import LichtstandKit

/// Eine Anfrage an unseren Server. Es gibt genau diese sechs, und nur hier entstehen sie. Eine siebte braucht einen Fall in `Kind`
/// und damit eine Zeile im Kanarientest.
public struct ServerCall: Sendable, Equatable {
    public enum Kind: String, Sendable, CaseIterable { case signUp, refresh, account, deleteAccount, chat, meal }

    public let kind: Kind
    public let method: String
    /// Pfad samt Suchteil, ohne Adresse.
    public let path: String
    let content: JSONValue?
    public var body: Data? { content?.encoded() }

    private init(_ kind: Kind, _ method: String, _ path: String, _ content: JSONValue? = nil) { self.kind = kind; self.method = method; self.path = path; self.content = content }

    /// Alles außer dem Löschen und dem Erneuern dafür braucht die Zustimmung.
    var needsConsent: Bool { kind != .deleteAccount && kind != .refresh }

    static func signUp(_ invite: InviteCode) -> ServerCall { ServerCall(.signUp, "POST", "/auth/v1/signup", ["data": ["invite": .string(invite.text)]]) }
    static func refresh(_ token: String) -> ServerCall { ServerCall(.refresh, "POST", "/auth/v1/token?grant_type=refresh_token", ["refresh_token": .string(token)]) }
    static let account = ServerCall(.account, "GET", "/functions/v1/account")
    static let deleteAccount = ServerCall(.deleteAccount, "DELETE", "/functions/v1/account")

    static func chat(_ log: ChatLog, model: AssistantModel) -> ServerCall {
        var body: [String: JSONValue] = ["kind": "chat", "contract": .number(Double(ActionCatalog.contract)), "model": .string(model.rawValue), "persona": .string(log.persona.rawValue), "messages": .array(log.messages)]
        if let revision = log.revision { body["revision"] = .string(revision) }
        return ServerCall(.chat, "POST", "/functions/v1/ai", .object(body))
    }

    /// Beschreibung, Foto oder beides. `nil`, wenn beides fehlt.
    public static func meal(_ description: String, photo: OutgoingPhoto?) -> ServerCall? {
        let text = String(description.trimmingCharacters(in: .whitespacesAndNewlines).prefix(longestDescription))
        guard photo != nil || !text.isEmpty else { return nil }
        var content: [JSONValue] = []
        if let photo { content.append(photo.block) }
        let request = photo == nil ? "Schätze diese Mahlzeit: \(text)" : text.isEmpty ? "Schätze die Mahlzeit auf dem Foto." : "Schätze die Mahlzeit auf dem Foto. Angabe dazu: \(text)"
        content.append(["type": "text", "text": .string(request)])
        return ServerCall(.meal, "POST", "/functions/v1/ai", ["kind": "meal", "contract": .number(Double(ActionCatalog.contract)), "messages": [["role": "user", "content": .array(content)]]])
    }
    public static let longestDescription = 1000
}

/// Einladungscode mit 10 Zeichen, ohne die verwechselbaren I, L, O, 0 und 1.
public struct InviteCode: Sendable, Equatable {
    static let alphabet = Set("ABCDEFGHJKMNPQRSTUVWXYZ23456789"), length = 10
    let text: String
    public init?(_ typed: String) {
        text = Self.letters(typed)
        guard text.count == Self.length, text.allSatisfy(Self.alphabet.contains) else { return nil }
    }
    private static func letters(_ typed: String) -> String { String(typed.uppercased().filter { !$0.isWhitespace && !"-–—".contains($0) }) }
    /// Bringt erst den vollständigen Code in Form: Großbuchstaben, höchstens 10 Zeichen, in der Mitte ein Strich. Vorher bleibt das
    /// Getippte stehen, denn wer ein Feld beim Tippen umschreibt, verliert bei schnellem Tippen Zeichen.
    public static func tidied(_ typed: String) -> String {
        let plain = letters(typed).prefix(length)
        return plain.count == length && plain.allSatisfy(alphabet.contains) ? "\(plain.prefix(5))-\(plain.dropFirst(5))" : typed
    }
    /// Ein Zeichen, das in keinem Code vorkommt.
    public static func hasForeign(_ typed: String) -> Bool { !letters(typed).allSatisfy(alphabet.contains) }
}

/// Ein Foto, wie es das iPhone verlassen darf: ohne Ort, Aufnahmedaten, Vorschaubild und Kommentar. Die Anfrage nimmt nichts anderes.
public struct OutgoingPhoto: Sendable, Equatable {
    public static let longestSide = 1568, largestSize = 1_500_000
    public let jpeg: Data
    var block: JSONValue { ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": .string(jpeg.base64EncodedString())]] }

    /// Lässt alle Zusatzangaben weg. `nil`, wenn es kein JPEG ist oder zu groß für den Server.
    public init?(_ data: Data) {
        let bytes = [UInt8](data)
        guard bytes.count > 4, bytes[0] == 0xFF, bytes[1] == 0xD8 else { return nil }
        var kept: [UInt8] = [0xFF, 0xD8], at = 2, isSized = false
        while true {
            guard at + 4 <= bytes.count, bytes[at] == 0xFF else { return nil }
            let marker = bytes[at + 1]
            if marker == 0xFF { at += 1; continue }      // Füllbyte
            let length = Int(bytes[at + 2]) << 8 | Int(bytes[at + 3]), end = at + 2 + length
            guard length >= 2, end <= bytes.count else { return nil }
            switch marker {
            // APP0 (JFIF) und APP14 (Farbraum) braucht das Bild selbst. Alle anderen Anhänge und Kommentare fallen weg.
            case 0xE1...0xED, 0xEF, 0xFE: break
            case 0xC0...0xC3, 0xC5...0xC7, 0xC9...0xCB, 0xCD...0xCF:
                guard length >= 7 else { return nil }
                let height = Int(bytes[at + 5]) << 8 | Int(bytes[at + 6]), width = Int(bytes[at + 7]) << 8 | Int(bytes[at + 8])
                guard min(width, height) > 0, max(width, height) <= Self.longestSide else { return nil }
                isSized = true
                kept += bytes[at..<end]
            default: kept += bytes[at..<end]
            }
            at = end
            if marker == 0xDA { break }
        }
        // Ab hier Bilddaten bis zum Ende des Bildes. Was manche Kameras dahinter anhängen (Vorschau, Video), bleibt weg.
        guard isSized, let last = Self.end(of: bytes, from: at) else { return nil }
        kept += bytes[at..<last]
        guard kept.count <= Self.largestSize else { return nil }
        jpeg = Data(kept)
    }

    /// Hinter dem Schlusszeichen FF D9. In den Bilddaten selbst steht nach FF nur 00 oder ein Neustartzeichen, dazwischen können
    /// weitere Abschnitte mit eigener Länge liegen.
    private static func end(of bytes: [UInt8], from start: Int) -> Int? {
        var at = start
        while at + 1 < bytes.count {
            guard bytes[at] == 0xFF else { at += 1; continue }
            switch bytes[at + 1] {
            case 0xD9: return at + 2
            case 0x00, 0xD0...0xD7: at += 2
            case 0xFF: at += 1
            case 0xC4, 0xDA, 0xDB, 0xDD:
                guard at + 3 < bytes.count else { return nil }
                at += 2 + (Int(bytes[at + 2]) << 8 | Int(bytes[at + 3]))
            default: return nil      // Zusatzangaben mitten im Bild
            }
        }
        return nil
    }
}
