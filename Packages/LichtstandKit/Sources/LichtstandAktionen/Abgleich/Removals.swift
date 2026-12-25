import Foundation

/// Was auf dem Server noch wegmuss, weil der Nutzer es verlangt hat. Liegt in einer eigenen Datei, getrennt vom Stand der Freigaben:
/// Kein neuer Stand, kein Neustart, kein „Nur hier löschen“ und kein neuer Code kann den Auftrag überschreiben. Er wird nur größer
/// (`ask`), durch eine Bestätigung des Servers kleiner (`confirm…`) oder, wenn die Anmeldung weg ist, zu einem Hinweis (`giveUp`).
public struct Removals: Codable, Sendable, Equatable {
    struct Order: Codable, Sendable, Equatable {
        /// Die Anmeldung, zu der Kopie und Verbindungen gehören. Mit einer anderen erreicht man sie nicht.
        let signIn: String
        /// Übertragung beenden: ganze Kopie und jede Verbindung.
        var hasEverything = false
        /// Dazu das Konto selbst, nach „Nur hier löschen“.
        var hasAccount = false
        var areas: Set<ShareArea> = [], connections: Set<String> = []
        /// Programme, deren Zustimmung bei der Anmeldung nach dem Trennen noch zu widerrufen ist.
        var clients: Set<String> = []
        /// Nach einem Ablehnen mit offenem Ausgang: Kennung und Beginn der Verbindungen von vorher. Jede andere ist zu trennen.
        /// Der Beginn gehört dazu, weil dieselbe KI beim neuen Verbinden ihre Kennung behält.
        var known: [String: Date]?
        /// Darunter war eine KI, die vorher schon verbunden war. Ihr neues Erlauben hat die frühere Verbindung ersetzt, beide sind weg.
        var hasReplaced = false
        /// Letzte Übertragung, von der dieses iPhone weiß.
        var lastSent: Date?

        init(signIn: String) { self.signIn = signIn }
        /// Fehlt ein Feld, etwa nach einem Update, bleibt der Rest des Auftrags.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            signIn = try c.decode(String.self, forKey: .signIn)
            hasEverything = try c.decodeIfPresent(Bool.self, forKey: .hasEverything) ?? false
            hasAccount = try c.decodeIfPresent(Bool.self, forKey: .hasAccount) ?? false
            areas = try c.decodeIfPresent(Set<ShareArea>.self, forKey: .areas) ?? []
            connections = try c.decodeIfPresent(Set<String>.self, forKey: .connections) ?? []
            clients = try c.decodeIfPresent(Set<String>.self, forKey: .clients) ?? []
            known = try c.decodeIfPresent([String: Date].self, forKey: .known)
            hasReplaced = try c.decodeIfPresent(Bool.self, forKey: .hasReplaced) ?? false
            lastSent = try c.decodeIfPresent(Date.self, forKey: .lastSent)
        }
        var isEmpty: Bool { !hasEverything && !hasAccount && areas.isEmpty && connections.isEmpty && clients.isEmpty && known == nil }
        /// Der Nutzer wartet noch auf etwas. Der Widerruf danach räumt nur auf.
        var hasCopy: Bool { hasEverything || !areas.isEmpty || !connections.isEmpty || known != nil }
        var isPromise: Bool { hasAccount || hasCopy }
    }

    /// Was dort bleibt, weil die Anmeldung dafür weg ist. Steht auf der Seite, bis der Nutzer es gelesen hat.
    public struct Leftover: Codable, Sendable, Equatable {
        /// Spätestens dann hat der Server die Werte von selbst gelöscht. `nil`: Dort liegt keine Kopie mehr, nur noch der Zugang.
        public let until: Date?
        /// Das Löschen oder Trennen war schon verlangt.
        public let wasPromised: Bool
        /// Ob dort überhaupt etwas liegt, ließ sich nicht mehr prüfen.
        public var isUnsure = false
    }

    /// Beleg, dass der Server den Vorgang abgelehnt und danach die Verbindungen genannt hat. Nur `SyncEngine.findUnwanted` stellt ihn aus.
    struct Checked { let known: [String: Date] }

    private(set) var order: Order?
    public private(set) var leftover: Leftover?

    public init() {}
    var isEmpty: Bool { order == nil && leftover == nil }

    /// Übernimmt, was gesichert war. Dazwischen kann schon etwas Neues verlangt worden sein.
    mutating func take(_ saved: Removals) {
        let new = self
        self = saved
        if let more = new.order {
            if let order, order.signIn != more.signIn { giveUp(until: (order.lastSent ?? Date()).addingTimeInterval(SyncText.keepingTime)) }
            ask(more.signIn, lastSent: more.lastSent) {
                $0.hasEverything = $0.hasEverything || more.hasEverything; $0.hasAccount = $0.hasAccount || more.hasAccount
                $0.areas.formUnion(more.areas); $0.connections.formUnion(more.connections); $0.clients.formUnion(more.clients); $0.known = $0.known ?? more.known
                $0.hasReplaced = $0.hasReplaced || more.hasReplaced
            }
        }
        leftover = new.leftover ?? leftover
    }

    /// Ergänzt den Auftrag. Einen für eine andere Anmeldung muss vorher `giveUp` abgeschlossen haben.
    mutating func ask(_ signIn: String, lastSent: Date?, _ more: (inout Order) -> Void) {
        var next = order ?? Order(signIn: signIn)
        more(&next)
        next.lastSent = [next.lastSent, lastSent].compactMap { $0 }.max()
        order = next.isEmpty ? nil : next
    }

    // MARK: Vom Server bestätigt

    private mutating func confirm(_ change: (inout Order) -> Void) {
        guard var next = order else { return }
        change(&next)
        order = next.isEmpty ? nil : next
    }
    mutating func confirmAccount() { order = nil }
    /// Mit der Kopie sind auch alle Bereiche, Verbindungen und der laufende Vorgang weg. Das gilt auch für das, was erst während des Wartens
    /// dazukam: Solange der Auftrag besteht, gibt `SyncEngine.allows` nichts Neues frei, und ein Erlauben von vorher findet keinen Vorgang mehr.
    mutating func confirmEverything(clients: Set<String>) { confirm { $0.hasEverything = false; $0.areas = []; $0.connections = []; $0.known = nil; $0.hasReplaced = false; $0.clients.formUnion(clients) } }
    mutating func confirm(_ area: ShareArea) { confirm { $0.areas.remove(area) } }
    mutating func confirm(connection: String, client: String?) { confirm { $0.connections.remove(connection); if let client { $0.clients.insert(client) } } }
    /// Nur mit dem Ergebnis der Prüfung: Ein Ablehnen, das erst danach dazukam, bleibt offen.
    mutating func confirm(_ checked: Checked) { confirm { if $0.known == checked.known { $0.known = nil; $0.hasReplaced = false } } }
    mutating func confirm(clients: Set<String>) { confirm { $0.clients.subtract(clients) } }

    // MARK: Nicht mehr möglich

    /// Der Nutzer benutzt sein Konto weiter, nachdem er alles gelöscht hatte. Kopie und Verbindungen gehen trotzdem weg.
    mutating func keepAccount() { confirm { if $0.hasAccount { $0.hasAccount = false; $0.hasEverything = true } } }
    /// Die Anmeldung ist weg. `until`: `nil`, wenn dort keine Kopie mehr liegt.
    mutating func giveUp(until: Date?, isUnsure: Bool = false) {
        let last = [until, leftover?.until].compactMap { $0 }.max()
        if last != nil || order?.hasAccount == true { leftover = Leftover(until: last, wasPromised: order?.isPromise == true || leftover?.wasPromised == true, isUnsure: isUnsure && leftover?.isUnsure != false) }
        order = nil
    }
    mutating func dismissLeftover() { leftover = nil }
}

extension Removals.Leftover {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(until: try c.decodeIfPresent(Date.self, forKey: .until), wasPromised: try c.decodeIfPresent(Bool.self, forKey: .wasPromised) ?? false,
                  isUnsure: try c.decodeIfPresent(Bool.self, forKey: .isUnsure) ?? false)
    }
}
