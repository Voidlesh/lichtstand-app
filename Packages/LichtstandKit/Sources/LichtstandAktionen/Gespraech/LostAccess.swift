/// Claude ist gewählt, aber der Zugang fehlt: Was die App beim Öffnen dazu sagt.
public enum LostAccess: Sendable, Equatable {
    /// Alles in Ordnung, oder Claude ist nicht gewählt.
    case nothing
    /// Der Schlüsselbund ist noch gesperrt. Das nächste Öffnen entscheidet.
    case later
    /// Bis Fassung 1.0 fragte die App mit dem eigenen Schlüssel des Nutzers.
    case oldKey
    /// Zum Beispiel nach dem Umzug auf ein neues iPhone: Die Einstellung zieht mit um, der Zugang bleibt auf dem alten.
    case missing

    /// `nil` heißt jeweils: Der Schlüsselbund gab keine Auskunft.
    public init(isClaudeChosen: Bool, hasServer: Bool, access: ServerSession.Access?, hasOldKey: Bool?) {
        guard isClaudeChosen else { self = .nothing; return }
        guard let access, let hasOldKey else { self = .later; return }
        guard access == ServerSession.Access.none else { self = .nothing; return }
        // Ohne Server taucht Claude nirgends auf, auch nicht in einem Hinweis.
        self = hasOldKey ? .oldKey : hasServer ? .missing : .nothing
    }

    /// Der alte Schlüssel wird erst gelöscht, wenn über ihn entschieden ist.
    public var mayForgetOldKey: Bool { self != .later }

    public var note: String? {
        switch self {
        case .nothing, .later: nil
        case .oldKey: "Dein eigener API-Schlüssel wird nicht mehr benutzt, deshalb antwortet Lichtstand wieder selbst aus deinen Berichten. Ändern kannst du das in den Einstellungen unter „Assistent“."
        case .missing: "Auf diesem iPhone fehlt dein Zugang zu Claude. Du brauchst dafür einen neuen Einladungscode und gibst ihn in den Einstellungen unter „Assistent“ ein. Bis dahin antwortet Lichtstand selbst aus deinen Berichten."
        }
    }
}
