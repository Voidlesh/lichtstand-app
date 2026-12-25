import Foundation
import LichtstandKit

/// Eine Anfrage an unseren Server. Es gibt genau diese, und nur hier entstehen sie. Eine weitere braucht einen Fall in `Kind`
/// und damit eine Zeile im Kanarientest.
public struct ServerCall: Sendable, Equatable {
    public enum Kind: String, Sendable, CaseIterable {
        case signUp, refresh, account, deleteAccount, chat, meal, cards
        // Deine eigene KI: Kopie der freigegebenen Bereiche, Verbinden, Verbindungen.
        case putArea, deleteArea, deleteCopy, newPairing, pairing, confirmPairing, authorization, consentToClient, approvePairing, denyPairing
        case connections, changeConnection, deleteConnection, revokeClient
        // Was eine verbundene KI ändern möchte, und was daraus wurde.
        case changes, reportChange
        // Recherche im Netz.
        case research
    }
    /// Welche Zustimmung eine Anfrage braucht.
    enum Consent { case none, claude, copy, any }

    public let kind: Kind
    public let method: String
    /// Pfad samt Suchteil, ohne Adresse.
    public let path: String
    let content: JSONValue?
    public var body: Data? { content?.encoded() }

    /// Nur bei `putArea`.
    private(set) var area: ShareArea?

    private init(_ kind: Kind, _ method: String, _ path: String, _ content: JSONValue? = nil) { self.kind = kind; self.method = method; self.path = path; self.content = content }

    /// Löschen, Trennen und Ablehnen gehen immer, auch das Erneuern und die Liste, die man dafür braucht.
    var consent: Consent {
        switch kind {
        case .chat, .meal, .research, .cards: .claude
        case .signUp, .account: .any
        case .putArea, .newPairing, .pairing, .confirmPairing, .authorization, .consentToClient, .approvePairing, .changeConnection, .changes: .copy
        case .refresh, .deleteAccount, .deleteArea, .deleteCopy, .denyPairing, .connections, .deleteConnection, .revokeClient, .reportChange: .none
        }
    }

    /// So viel liest die App höchstens von einer Antwort. Nur Pläne von außen sind lang: höchstens 50 Änderungen zu je etwa 40 KB.
    var longestAnswer: Int { kind == .changes ? 4_194_304 : 65_536 }

    static func signUp(_ invite: InviteCode) -> ServerCall { ServerCall(.signUp, "POST", "/auth/v1/signup", ["data": ["invite": .string(invite.text)]]) }
    static func refresh(_ token: String) -> ServerCall { ServerCall(.refresh, "POST", "/auth/v1/token?grant_type=refresh_token", ["refresh_token": .string(token)]) }
    static let account = ServerCall(.account, "GET", "/functions/v1/account")
    static let deleteAccount = ServerCall(.deleteAccount, "DELETE", "/functions/v1/account")

    // MARK: Deine eigene KI

    /// `data` kommt nur aus `AreaExport`. `nil`, wenn Fassung oder Zeitpunkt fehlen oder es Beispieldaten sind.
    static func putArea(_ area: ShareArea, _ data: JSONValue, sharing: Int) -> ServerCall? {
        guard let schema = data["schema"], let time = data["as_of"], data["is_demo"]?.flag == false else { return nil }
        var call = ServerCall(.putArea, "PUT", "/functions/v1/sync/areas/\(area.rawValue)", ["schema": schema, "as_of": time, "sharing": .number(Double(sharing)), "data": data])
        call.area = area
        return call
    }
    static func deleteArea(_ area: ShareArea) -> ServerCall { ServerCall(.deleteArea, "DELETE", "/functions/v1/sync/areas/\(area.rawValue)") }
    static let deleteCopy = ServerCall(.deleteCopy, "DELETE", "/functions/v1/sync")

    static let newPairing = ServerCall(.newPairing, "POST", "/functions/v1/connect/pairings")
    static let pairing = ServerCall(.pairing, "GET", "/functions/v1/connect/pairings/current")
    static func confirmPairing(_ number: Int) -> ServerCall { ServerCall(.confirmPairing, "POST", "/functions/v1/connect/confirm", ["number": .number(Double(number))]) }
    static let denyPairing = ServerCall(.denyPairing, "POST", "/functions/v1/connect/deny")
    /// `redirect`: Dorthin springt nur das Browserfenster mit der Zahl, nie die App. `writing`: wo sie auch ändern darf.
    static func approvePairing(_ areas: [ShareArea], writing: [ShareArea], redirect: String) -> ServerCall {
        ServerCall(.approvePairing, "POST", "/functions/v1/connect/approve", ["areas": names(areas), "write_areas": names(writing), "redirect_url": .string(redirect)])
    }
    /// Die Kennung stammt vom Server und landet im Pfad, deshalb nur harmlose Zeichen.
    static func authorization(_ id: String) -> ServerCall? { isPlain(id) ? ServerCall(.authorization, "GET", "/auth/v1/oauth/authorizations/\(id)") : nil }
    static func consentToClient(_ id: String) -> ServerCall? { isPlain(id) ? ServerCall(.consentToClient, "POST", "/auth/v1/oauth/authorizations/\(id)/consent", ["action": "approve"]) : nil }

    static let connections = ServerCall(.connections, "GET", "/functions/v1/connect/connections")
    static func changeConnection(_ connection: AIConnection, _ areas: [ShareArea], writing: [ShareArea]) -> ServerCall {
        ServerCall(.changeConnection, "PATCH", "/functions/v1/connect/connections/\(connection.id)", ["areas": names(areas), "write_areas": names(writing)])
    }
    static func deleteConnection(_ id: String) -> ServerCall? { isPlain(id) ? ServerCall(.deleteConnection, "DELETE", "/functions/v1/connect/connections/\(id)") : nil }
    static func revokeClient(_ id: String) -> ServerCall? { isPlain(id) ? ServerCall(.revokeClient, "DELETE", "/auth/v1/user/oauth/grants?client_id=\(id)") : nil }

    static let changes = ServerCall(.changes, "GET", "/functions/v1/sync/changes")
    /// Nur ein Zustand und höchstens ein fester Grund. Texte aus Ablehnungen und Ergebnissen haben hier keinen Platz.
    static func reportChange(_ id: UUID, _ report: ChangeReport) -> ServerCall {
        var body: [String: JSONValue] = ["state": .string(report.state.rawValue)]
        if let reason = report.reason { body["reason"] = .string(reason.rawValue) }
        return ServerCall(.reportChange, "POST", "/functions/v1/sync/changes/\(id.uuidString.lowercased())", .object(body))
    }

    private static func names(_ areas: [ShareArea]) -> JSONValue { .array(areas.map { .string($0.rawValue) }) }
    private static func isPlain(_ id: String) -> Bool { !id.isEmpty && id.count <= 100 && id.utf8.allSatisfy { $0 == 45 || $0 == 95 || (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) } }

    // MARK: Assistent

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

    /// Nur die Frage. Verlauf, Werte, Gedächtnis und Persönlichkeit haben hier keinen Platz.
    static func research(_ question: ResearchQuestion) -> ServerCall {
        ServerCall(.research, "POST", "/functions/v1/ai", ["kind": "research", "contract": .number(Double(ActionCatalog.contract)), "question": .string(question.text)])
    }
    /// Karten für Übersicht und Fitness. Hinaus geht nur, was `CardBrief` kennt.
    static func cards(_ brief: CardBrief) -> ServerCall {
        let text = String(decoding: brief.json.encoded(), as: UTF8.self)
        return ServerCall(.cards, "POST", "/functions/v1/ai", ["kind": "cards", "contract": .number(Double(ActionCatalog.contract)), "messages": [["role": "user", "content": [["type": "text", "text": .string(text)]]]]])
    }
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
