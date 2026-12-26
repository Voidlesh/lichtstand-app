import Foundation
import LichtstandKit

/// Warum eine Anfrage an den Server oder eine Antwort nicht ging. Trägt nie einen fremden Fehlertext.
public struct ServerProblem: Error, Equatable, Sendable {
    public enum Code: String, Sendable, CaseIterable {
        // Vom Server, siehe `Vertrag/`.
        case invalidRequest = "invalid_request", unauthorized, blocked, modelNotAllowed = "model_not_allowed", revisionChanged = "revision_changed"
        case appOutdated = "app_outdated", conversationTooLong = "conversation_too_long", busy, photoLimit = "photo_limit", quotaUsed = "quota_used"
        case unavailable, aiOff = "ai_off", budgetUsed = "budget_used", overloaded, timeout, `internal`
        // Deine eigene KI.
        case syncOff = "sync_off", mcpOff = "mcp_off", sharingStopped = "sharing_stopped", areaTooLarge = "area_too_large", notFound = "not_found"
        case wrongNumber = "wrong_number", usedTwice = "used_twice", codeExpired = "code_expired", requestExpired = "request_expired", denied
        case notReady = "not_ready", addressNotAllowed = "address_not_allowed", startedBefore = "started_before", changeClosed = "change_closed"
        // Recherche im Netz.
        case researchOff = "research_off"
        // Auf dem iPhone festgestellt.
        case offline, notLoaded, interrupted, noConsent, inviteInvalid, tooManyTries, notSaved, refused, schemaFailed, cut, empty, tooManySteps, unusable, memoryChanged, photosFull
        case calendarChanged
    }
    /// Was die App als Knopf anbietet, das Wichtigste zuerst.
    public enum Remedy: Sendable, Equatable { case retry, newChat, withoutClaude, signIn, settings, describe, byHand }

    public let code: Code
    /// Nur bei `quotaUsed`.
    public var resetsAt: Date?
    /// Nur bei `revisionChanged`: die Fassung für den nächsten Versuch.
    var revision: String?
    public init(_ code: Code, resetsAt: Date? = nil) { self.code = code; self.resetsAt = resetsAt }
    /// So lange bringt ein neuer Versuch sicher nichts. `nil`, sobald es wieder geht oder das Ende unbekannt ist.
    public func pause(at now: Date) -> Date? { code == .quotaUsed ? resetsAt.flatMap { $0 > now ? $0 : nil } : nil }
    /// Die Sperre ist vorbei, der Satz dazu stimmt nicht mehr.
    public func isOver(at now: Date) -> Bool { code == .quotaUsed && resetsAt.map { $0 <= now } ?? false }

    /// Antwort des Servers oder letztes Ereignis im Strom. Unbekanntes gilt als gestört.
    init(_ body: JSONValue?, status: Int? = nil) {
        code = body?["code"]?.text.flatMap(Code.init(rawValue:)) ?? (status == 401 ? .unauthorized : .unavailable)
        resetsAt = body?["resets_at"]?.text.flatMap(Date.init(serverText:)); revision = body?["revision"]?.text
    }

    public var remedies: [Remedy] { remedies(hasEffect: false) }
    /// `hasEffect`: Dieselbe Antwort hat schon etwas eingetragen oder vorgeschlagen. Reißt sie dann ab, soll nur Claude weitermachen.
    /// `hasPhoto`: An der Frage hing ein Foto. Das versteht nur Claude, also bleibt, das Essen zu beschreiben oder selbst einzutragen.
    public func remedies(hasEffect: Bool, hasPhoto: Bool = false) -> [Remedy] {
        let known: [Remedy] = switch code {
        case .interrupted where hasEffect: [.retry]
        case .invalidRequest, .conversationTooLong, .memoryChanged, .calendarChanged, .photosFull: [.newChat]
        case .unauthorized: [.signIn, .withoutClaude]
        case .inviteInvalid: [.signIn]
        case .noConsent: [.settings, .withoutClaude]
        case .modelNotAllowed: [.settings]
        case .appOutdated, .quotaUsed, .budgetUsed, .aiOff, .blocked, .refused, .schemaFailed, .cut: [.withoutClaude]
        case .overloaded, .unavailable, .internal, .timeout, .empty, .offline, .interrupted: [.retry, .withoutClaude]
        case .busy, .notLoaded, .notSaved, .unusable, .revisionChanged: [.retry]
        case .syncOff, .mcpOff, .researchOff: [.retry]
        case .photoLimit: [.describe, .byHand]
        case .tooManySteps, .tooManyTries, .sharingStopped, .areaTooLarge, .notFound, .wrongNumber, .usedTwice, .codeExpired, .requestExpired, .denied, .notReady,
             .addressNotAllowed, .startedBefore, .changeClosed: []
        }
        guard hasPhoto, code != .photoLimit else { return known }
        // Beschreiben hilft nur, wo Claude gleich noch antworten kann.
        let canAsk = [.refused, .schemaFailed, .cut, .tooManySteps, .empty, .timeout, .interrupted, .photosFull].contains(code) && !hasEffect
        return known.filter { $0 != .withoutClaude } + (canAsk ? [.describe] : []) + (hasEffect || code == .busy || code == .notLoaded || code == .inviteInvalid ? [] : [.byHand])
    }

    /// Ein bis drei kurze Sätze: was los ist und was hilft. `hasEntry`: Dieselbe Antwort hat vorher schon etwas eingetragen.
    /// `hasEffect`, `hasPhoto`: wie bei `remedies`. Der Text nennt nur Wege, für die es dort einen Knopf gibt.
    public func text(calendar: Calendar = .current, hasEntry: Bool = false, hasEffect: Bool = false, hasPhoto: Bool = false) -> String {
        if hasPhoto, let text = photoText(hasEffect: hasEffect || hasEntry) { return text }
        return switch code {
        case .invalidRequest: "Dieses Gespräch lässt sich nicht fortsetzen. Beginne ein neues."
        case .unauthorized: "Deine Anmeldung ist abgelaufen. Mit einem neuen Einladungscode geht es weiter."
        case .blocked: "Dein Zugang ist gesperrt. Melde dich bei der Person, die dir den Code gegeben hat."
        case .modelNotAllowed: "„Gründlich“ gehört nicht zu deinem Zugang. Wähle „Standard“."
        case .appOutdated: "Diese Version kann nicht mehr mit Claude sprechen. Bitte aktualisiere Lichtstand."
        case .conversationTooLong: "Das Gespräch ist lang geworden. In einem neuen geht es weiter."
        case .busy: "Es läuft noch eine andere Anfrage. Warte einen Moment."
        case .photoLimit: "Für heute sind alle Fotos verbraucht, morgen geht es weiter. Beschreib dein Essen oder trag es selbst ein."
        case .quotaUsed: "Dein Kontingent ist \(resetsAt.map { "bis \(Self.moment($0, calendar)) " } ?? "")aufgebraucht."
        case .aiOff, .budgetUsed: "Claude macht gerade Pause. Versuche es später noch einmal."
        case .overloaded: "Claude ist gerade überlastet. Versuche es gleich noch einmal."
        case .unavailable, .internal, .revisionChanged: "Claude ist gerade nicht erreichbar. Versuche es gleich noch einmal."
        case .timeout: "Die Antwort hat zu lange gedauert."
        case .offline: "Keine Internetverbindung. Prüfe dein Netz und versuche es noch einmal."
        case .notLoaded: "Deine Werte sind gerade nicht geladen. Versuche es gleich noch einmal."
        case .interrupted: "Die Verbindung ist mitten in der Antwort abgebrochen."
        case .noConsent: "Ohne deine Zustimmung geht nichts an Claude."
        case .inviteInvalid: "Dieser Code gilt nicht. Er ist falsch, abgelaufen oder schon benutzt."
        case .tooManyTries: "Das waren zu viele Versuche. Warte ein paar Minuten."
        case .notSaved: "Der Schlüsselbund hat den Zugang nicht angenommen. Entsperre dein iPhone und versuche es noch einmal."
        case .refused: "Claude beantwortet diese Frage nicht. Lichtstand kann es ohne Claude versuchen, oder du fragst anders."
        case .schemaFailed: "Claude hat keine brauchbare Antwort geliefert. \(hasEntry ? "Was darüber als eingetragen steht, gilt." : "Es wurde nichts eingetragen.")"
        case .cut: "Die Antwort wurde zu lang und bricht hier ab. Was fehlt, wurde nicht ausgeführt. Frag nach einem kleineren Teil."
        case .empty: "Claude hat keine Antwort geliefert."
        case .tooManySteps: "Dafür müsste Claude zu viel nachlesen. Frag bitte genauer."
        case .syncOff, .mcpOff: "Unser Server macht gerade Pause. Versuche es später noch einmal."
        case .sharingStopped: "Die Freigabe wurde beendet. Schalte sie bitte neu ein."
        case .areaTooLarge: "Der Bereich ist zu groß für die Übertragung. Die übrigen gehen weiter hinaus."
        case .notFound: "Das gibt es auf dem Server nicht mehr."
        case .wrongNumber: "Die Zahl war falsch. Es wurde nichts freigegeben. Hol dir einen neuen Code."
        case .usedTwice: "Dein Code wurde zweimal benutzt. Es wurde nichts freigegeben. Hol dir einen neuen."
        case .codeExpired, .requestExpired: "Der Code ist abgelaufen. Hol dir einen neuen."
        case .denied: "Abgelehnt. Es wurde nichts freigegeben."
        case .notReady: "Die Bestätigung ging unterwegs verloren. Hol dir einen neuen Code."
        case .addressNotAllowed: "Lichtstand unterstützt diese KI noch nicht. Es wurde nichts freigegeben."
        case .startedBefore: "Die Verbindung war schon vor dem Code gestartet. Hol dir einen neuen Code und starte sie danach neu."
        case .changeClosed: "Dieser Vorschlag ist nicht mehr offen."
        case .memoryChanged: "Dieses Gespräch kennt Gemerktes, das du gelöscht, geändert oder ausgeschaltet hast. Davon geht nichts mehr an Claude. Beginne ein neues."
        case .photosFull: "In diesem Gespräch stecken schon \(CoachQuestion.mostPhotos) Fotos, mehr gehen nicht. In einem neuen kannst du wieder eins anhängen."
        case .researchOff: "Die Suche im Netz macht gerade Pause. Versuche es später noch einmal."
        case .calendarChanged: "Hier stehen Termine, die der Assistent nicht mehr lesen darf. Davon geht nichts mehr an Claude. Beginne ein neues Gespräch."
        case .unusable: "Es kam keine brauchbare Schätzung zurück. Versuche es noch einmal."
        }
    }

    /// Derselbe Grund auf den Seiten für die eigene KI. Dort antwortet nicht Claude, sondern unser Server.
    public func copyText(calendar: Calendar = .current) -> String {
        switch code {
        case .appOutdated: "Diese Version kann nicht mehr übertragen. Bitte aktualisiere Lichtstand."
        case .invalidRequest, .modelNotAllowed: "Der Server hat das nicht angenommen. Aktualisiere Lichtstand und versuche es noch einmal."
        case .unavailable, .internal, .revisionChanged, .overloaded, .busy, .empty: "Der Server ist gerade nicht erreichbar. Versuche es später noch einmal."
        case .timeout, .interrupted: "Die Verbindung zum Server ist abgebrochen."
        case .noConsent: "Ohne deine Zustimmung wird nichts übertragen."
        default: text(calendar: calendar)
        }
    }
    /// Ein neuer Versuch in ein paar Sekunden kann helfen.
    var isPassing: Bool { [.unavailable, .internal, .timeout, .interrupted, .offline, .overloaded, .busy].contains(code) }

    /// Mit Foto fehlt „Antwort ohne Claude“, dafür gibt es andere Knöpfe. `nil`: Der übliche Text passt.
    private func photoText(hasEffect: Bool) -> String? {
        switch code {
        case .refused: hasEffect ? "Claude beantwortet diese Frage nicht. Frag bitte anders." : "Claude beantwortet diese Frage nicht. Beschreib dein Essen mit Worten oder trag es selbst ein."
        case .cut: hasEffect ? nil : "Die Antwort wurde zu lang und bricht hier ab. Beschreib dein Essen mit Worten oder trag es selbst ein."
        case .tooManySteps: hasEffect ? nil : "Dafür müsste Claude zu viel nachlesen. Beschreib genauer, was du brauchst."
        case .aiOff, .budgetUsed: hasEffect ? "Claude macht gerade Pause. Später geht es weiter." : "Claude macht gerade Pause. Trag dein Essen solange selbst ein."
        default: nil
        }
    }

    /// „Montag, 0 Uhr“, Zahl und „Uhr“ bleiben in einer Zeile.
    static func moment(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date), minute = c.minute ?? 0
        let day = Format.weekday(DayKey(date, calendar: calendar).weekday)
        return "\(day), \(c.hour ?? 0)\(minute == 0 ? "" : String(format: ":%02d", minute))\u{A0}Uhr"
    }
}

extension Date {
    /// „2026-06-21T22:00:00Z“, auch mit Bruchteilen einer Sekunde.
    init?(serverText text: String) {
        let formatter = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [[.withInternetDateTime], [.withInternetDateTime, .withFractionalSeconds]] {
            formatter.formatOptions = options
            if let date = formatter.date(from: text) { self = date; return }
        }
        return nil
    }
}

/// Verbrauch der Woche.
public struct Quota: Codable, Sendable, Equatable {
    /// 0 bis 1.
    public let used: Double, resetsAt: Date
    public init(used: Double, resetsAt: Date) { self.used = min(max(used, 0), 1); self.resetsAt = resetsAt }

    init?(_ value: JSONValue?) {
        guard let used = value?["used"]?.double, used.isFinite, let date = value?["resets_at"]?.text.flatMap(Date.init(serverText:)) else { return nil }
        self.init(used: used, resetsAt: date)
    }
    /// Ganze Prozent. 100 erst, wenn wirklich nichts mehr übrig ist, und 0 nur ohne Verbrauch.
    public var percent: Int { used >= 1 ? 100 : used <= 0 ? 0 : min(max(Int((used * 100).rounded()), 1), 99) }
    public func resetText(calendar: Calendar = .current) -> String { ServerProblem.moment(resetsAt, calendar) }
}

/// Was der Zugang darf und was noch übrig ist (`GET /account`).
public struct AccountState: Sendable, Equatable {
    public let hasAI: Bool, models: [AssistantModel], quota: Quota, photosLeft: Int
    /// Übertragen und Verbinden sind auf dem Server eingeschaltet. Ältere Antworten ohne Angabe heißen nein.
    public let hasSync: Bool, hasReadAccess: Bool
    /// Nummer der laufenden Freigabe je Bereich.
    let sharing: [String: Int]
    init?(_ value: JSONValue?) {
        guard let ai = value?["features"]?["ai"]?.flag, let names = value?["models"]?.items, let quota = Quota(value?["quota"]), let photos = value?["photos_left"]?.int else { return nil }
        hasSync = value?["features"]?["sync"]?.flag ?? false; hasReadAccess = value?["features"]?["mcp_read"]?.flag ?? false
        sharing = (value?["sharing"]?.fields ?? [:]).compactMapValues(\.int)
        hasAI = ai; models = names.compactMap { $0.text.flatMap(AssistantModel.init(rawValue:)) }; self.quota = quota; photosLeft = max(photos, 0)
    }
}
