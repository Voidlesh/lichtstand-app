import Foundation
import LichtstandAktionen
import LichtstandKit
import Observation

/// „Karten vom Assistenten“: holt sie höchstens einmal am Tag von selbst und einmal nach dem Herunterziehen und hebt sie bis zum Abend auf.
/// Fehlt etwas oder geht etwas schief, bleiben die festen Texte stehen, ohne Meldung.
@MainActor @Observable
final class Kartenvorrat {
    static let shared = Kartenvorrat()

    private var stock: CardStock
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Kennung der laufenden Anfrage. Eine abgebrochene ändert nichts mehr.
    @ObservationIgnored private var current: UUID?
    /// Heruntergezogen, während noch geprüft wurde, ob von selbst gefragt wird.
    @ObservationIgnored private var isPullWaiting = false

    private init() { stock = Self.stored() ?? CardStock(day: .today) }

    /// Eingeschaltet, Claude gewählt, Zustimmung da und keine Beispieldaten.
    static func isOn(_ model: AppModel) -> Bool { model.data.settings.assistantCards && model.coach == .claude && ServerZugang.shared.hasConsent }

    /// Was auf dieser Seite steht: die Hinweise der App, ergänzt um Karten von heute.
    func items(_ fixed: [Briefing], on page: AssistantCard.Page, day: DayKey, _ model: AppModel) -> [HintItem] {
        guard Self.isOn(model), day == model.day, stock.day == day else { return HintItem.stack(fixed, [], made: nil) }
        return HintItem.stack(fixed, stock.cards.filter { $0.page == page }, made: stock.made)
    }

    /// Wartet nicht: Die Seite ist auch ohne Karten vollständig.
    func refresh(_ model: AppModel, isPulled: Bool) {
        // Solange Apple Health nichts geliefert hat, gäbe es nur Karten über leere Tage.
        if current != nil { isPullWaiting = isPullWaiting || isPulled; return }
        guard Self.isOn(model), model.lastRefresh != nil || model.data.settings.demoMode, let session = ServerZugang.shared.session, ServerZugang.shared.isReady else { return }
        stock.move(to: model.day)
        guard stock.next(isPulled: isPulled, hasSleep: true) != nil else { return }
        let id = UUID()
        current = id
        task = Task {
            let hasAsked = await ask(session, model, isPulled: isPulled, id)
            guard current == id else { return }
            let wantsPull = isPullWaiting && !hasAsked
            current = nil; isPullWaiting = false
            if wantsPull { refresh(model, isPulled: true) }
        }
    }

    /// Liefert, ob eine Anfrage hinausging.
    private func ask(_ session: ServerSession, _ model: AppModel, isPulled: Bool, _ id: UUID) async -> Bool {
        guard let context = try? await model.readContext(), let brief = CardBrief(context), current == id, Self.isOn(model),
              let turn = stock.next(isPulled: isPulled, hasSleep: brief.hasSleep) else { return false }
        stock.begin(turn); save()
        do {
            let made = try await CardServer.make(brief, on: session)
            // Inzwischen kann alles gelöscht, die Zustimmung weg oder ein neuer Tag da sein.
            guard current == id, Self.isOn(model), stock.day == model.day else { return true }
            stock.take(made.cards, at: Date())
            ServerZugang.shared.note(made.quota)
        } catch {
            guard current == id else { return true }
            stock.fail(turn, error as? ServerProblem)
        }
        save()
        return true
    }

    /// Ausgeschaltet, Zustimmung zurückgezogen, anderer Anbieter oder alles gelöscht: Es bleibt nichts, auch nicht von einer laufenden Anfrage.
    /// `keepsCount`: Wer aus- und wieder einschaltet, bekommt dadurch keinen weiteren Versuch.
    func clear(keepsCount: Bool = false) {
        task?.cancel(); task = nil; current = nil; isPullWaiting = false
        if keepsCount { stock.removeCards(); save() } else { stock = CardStock(day: .today); save() }
    }

    // MARK: Ablage

    /// Eigene kleine Datei ohne Sicherung. Die Karten nennen Werte von heute und sind morgen wertlos.
    private static var file: URL? {
        #if DEBUG
        if NachgestellterServer.isOn { return nil }
        #endif
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appending(path: "karten.json")
    }
    private static func stored() -> CardStock? { file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(CardStock.self, from: $0) } }
    private func save() {
        guard var file = Self.file else { return }
        // Ein leerer Vorrat braucht keine Datei.
        if stock == CardStock(day: stock.day) { try? FileManager.default.removeItem(at: file); return }
        guard let data = try? JSONEncoder().encode(stock) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil else { return }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? file.setResourceValues(values)
    }
}
