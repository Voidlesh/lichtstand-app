import Foundation
import LichtstandAktionen
import LichtstandKit
import Observation

/// Welches Gespräch offen ist und welche im Hintergrund noch eine Antwort bekommen. Gespeichert sind sie in den eigenen Daten.
@MainActor @Observable
final class Gespraeche {
    static let shared = Gespraeche()

    private(set) var current = CoachGespraech(.normal)
    /// Ob das Gespräch gerade zu sehen ist. Sonst bekommt eine fertige Antwort einen Punkt.
    @ObservationIgnored var isVisible = false
    /// Ob im Eingabefeld schon etwas steht, Text oder Foto.
    var hasDraft: Bool { !current.entry.isEmpty }
    /// Nur dann darf eine Frage ins Eingabefeld zurück: Was hinausgeht, steht immer lesbar da. Sonst bleibt sie im Gespräch stehen.
    func takesBack(_ talk: CoachGespraech) -> Bool { isVisible && !hasDraft && talk === current }
    /// Verlassen, bevor die Antwort fertig war.
    @ObservationIgnored private var running: [UUID: CoachGespraech] = [:]
    /// Wovon abhängt, ob ein Gespräch weitergehen kann. `day` zählt nur ohne Claude.
    private struct Basis: Equatable { let day: DayKey?, coach: AppSettings.CoachProvider, isDemo: Bool, sharing: String; var isThorough: Bool }
    @ObservationIgnored private var basis: Basis?

    /// Die echte Zeit, auch mit Beispieldaten. Tests stellen sie vor.
    static var now: Date {
        #if DEBUG
        Date().addingTimeInterval(Pruefansicht.clockShift + Zuruf.clockShift)
        #else
        Date()
        #endif
    }

    /// Wartet, bis `end` vorbei ist. Tests stellen die Uhr mittendrin vor, deshalb schaut der Debug-Build immer wieder nach.
    static func wait(until end: Date) async {
        #if DEBUG
        while !Task.isCancelled, now <= end { try? await Task.sleep(for: .milliseconds(500)) }
        #else
        try? await Task.sleep(for: .seconds(end.timeIntervalSince(now) + 1))
        #endif
    }

    /// Fingerabdruck der Freigaben: Namen von Einträgen stehen nicht im Gespräch.
    static func sharing(_ model: AppModel) -> String { ChatSharing.mark(model.data.tags) }

    // MARK: Wechseln

    /// Beginnt neu, wenn das Gespräch nicht mehr zu Anbieter, Datenquelle oder Freigaben passt, ohne Claude auch am nächsten Tag.
    /// War das alte vertraulich, ist es das neue auch: Im Eingabefeld kann schon die nächste Frage stehen. Nur zwischen Beispieldaten und
    /// eigenen Daten geht keine Einstellung mit.
    func prepare(for model: AppModel) {
        prune(model)
        let settings = model.data.settings
        let new = Basis(day: model.coach == .claude ? nil : model.day, coach: model.coach, isDemo: settings.demoMode, sharing: Self.sharing(model), isThorough: settings.thoroughModel)
        guard new != basis else { return }
        if var old = basis {
            old.isThorough = new.isThorough
            let before = current
            // Ein anderes Modell gilt ab dem nächsten Gespräch, laufende Antworten bleiben dabei.
            if old == new { startNew(before.stage.plan) } else { forgetAll(keepsPlan: old.isDemo == new.isDemo) }
            // Mit denselben Einstellungen bleibt auch das Feld stehen.
            if old.isDemo == new.isDemo { current.entry = continued(before, model) }
        }
        basis = new
    }

    /// `plan` ohne Vorgabe: Jede Stelle sagt, ob das neue vertraulich bleibt.
    func startNew(_ plan: ConversationStage.Plan) { begin(CoachGespraech(plan)) }
    func begin(_ talk: CoachGespraech) { let text = kept; leave(); current = talk; current.entry = text }

    /// Was beim Wechsel und beim Löschen des offenen Gesprächs im Eingabefeld bleibt: Getipptes, aber nie ein Foto und nichts aus einem vertraulichen Gespräch.
    private var kept: CoachGespraech.Eingabe { current.entry.moved(EntryMove(continues: false, isConfidential: current.lifetime != nil, readsPhotos: false)) }
    /// Was mitgeht, wenn die App ein Gespräch in einem neuen mit denselben Einstellungen fortsetzt. Ein Foto versteht nur Claude.
    private func continued(_ old: CoachGespraech, _ model: AppModel) -> CoachGespraech.Eingabe {
        old.entry.moved(EntryMove(continues: true, isConfidential: old.lifetime != nil, readsPhotos: model.coach == .claude))
    }

    func open(_ id: UUID, _ model: AppModel) {
        guard id != current.id else { return seen(model) }
        let text = kept
        leave()
        if let live = running.removeValue(forKey: id) { current = live } else if let stored = model.data.talks[id] {
            current = CoachGespraech(stored, isDemo: model.data.settings.demoMode)
            if continuation(model) == .possible { current.offerRetry(model) }
        }
        if current.entry.isEmpty { current.entry = text }
        seen(model)
    }

    private func leave() { if current.isBusy { running[current.id] = current } }

    /// Bricht alles ab. Gespeicherte Gespräche bleiben. `keepsPlan` ist nur falsch, wenn danach andere Daten da sind.
    func forgetAll(keepsPlan: Bool) {
        for talk in running.values { talk.forget() }
        let text = current.entry.moved(EntryMove(continues: keepsPlan, isConfidential: current.lifetime != nil, readsPhotos: false))
        current.forget()
        running = [:]; current = CoachGespraech(keepsPlan ? current.stage.plan : .normal); current.entry = text
    }

    /// Beginnt neu, weil es im alten nicht weitergeht. Die gescheiterte Frage steht danach im Eingabefeld, auch mit ihrem Foto: Die Person setzt sie fort.
    /// Ein vertrauliches Gespräch bleibt vertraulich.
    func restart(_ model: AppModel) {
        let old = current, next = old.rest(model), question = old.messages.last { $0.role == .user }?.question
        startNew(old.stage.plan)
        current.entry = continued(old, model)
        guard old.failure != nil else { return }
        current.begin(after: next)
        guard !next.draft.isEmpty, let question else { return }
        // Getipptes bleibt stehen. Die alte Frage ist dann im alten Gespräch zu lesen, und das steht auch da.
        if old.entry.isEmpty { current.entry.put(question) } else { current.begin(note: "Deine letzte Frage steht noch im alten Gespräch unter „Gespräche“.") }
    }

    // MARK: Fragen

    /// Ob das offene Gespräch weitergehen kann. Ein neues immer.
    func continuation(_ model: AppModel, of other: CoachGespraech? = nil) -> Conversation.Continuation {
        let talk = other ?? current
        guard talk.stage.begun != nil, let stored = model.data.talks[talk.id] else { return .possible }
        return stored.continuation(provider: model.coach, sharing: Self.sharing(model), memories: model.data.sharedMemories, calendars: KalenderZugang.shared.sharedCalendars, now: Self.now)
    }

    func ask(_ question: CoachQuestion, _ model: AppModel, withoutClaude: Bool = false) { room(model); current.ask(question, model: model, withoutClaude: withoutClaude) }
    func ask(_ question: CoachFrage, _ model: AppModel) { room(model); current.ask(question, model: model) }
    func ask(following question: String, _ model: AppModel) { room(model); current.ask(following: question, model: model) }
    /// „Trotzdem schätzen“, wie `ask`: Geht es hier nicht weiter, steht die Frage im neuen Gespräch.
    func askAnyway(_ model: AppModel) {
        guard let question = current.held else { return }
        if continuation(model) == .possible { current.askAnyway(model) } else { ask(question.cleared(), model) }
    }
    /// Passt das offene nicht mehr, beginnt ein neues. War es vertraulich, ist es das neue auch. Was im Feld wartet, geht mit, auch das Foto:
    /// Die Person setzt dort fort, und die Frage kann von einer anderen Seite kommen. Ein Foto versteht nur Claude.
    private func room(_ model: AppModel) {
        guard continuation(model) != .possible else { return }
        let old = current
        startNew(old.stage.plan)
        current.entry = continued(old, model)
    }

    /// Eine Antwort ist fertig oder abgebrochen. `search`: Es war eine Suche im Netz, und so ging sie aus.
    func ended(_ talk: CoachGespraech, _ model: AppModel, search: ResearchCard.State? = nil) {
        if !talk.isBusy { running[talk.id] = nil }
        guard !(isVisible && talk === current), model.data.talks[talk.id] != nil else { return }
        model.update(\.talks, recompute: false) { $0.change(talk.id) { $0.isUnread = true } }
        if !isVisible { model.finishedAnswer = FinishedAnswer(id: talk.id, end: search.map(FinishedAnswer.End.init) ?? (talk.failure == nil ? .answered : .failed)) }
    }

    /// Das offene Gespräch ist zu sehen.
    func seen(_ model: AppModel) {
        if model.finishedAnswer?.id == current.id { model.finishedAnswer = nil }
        guard let stored = model.data.talks[current.id] else { return }
        // Ein normales Gespräch läuft nicht ab, dafür muss niemand die Datei neu schreiben.
        if stored.isUnread || stored.isConfidential { model.update(\.talks, recompute: false) { $0.change(stored.id) { $0.isUnread = false; $0.touch(Self.now) } } }
    }

    // MARK: Ändern

    func delete(_ id: UUID, _ model: AppModel) {
        if id == current.id {
            let text = kept
            current.forget(); current = CoachGespraech(current.stage.plan); current.entry = text
        }
        running.removeValue(forKey: id)?.forget()
        if model.finishedAnswer?.id == id { model.finishedAnswer = nil }
        // Vertrauliches steht in keiner Kopie, die der normalen bleibt dann.
        let hasCopies = model.data.talks[id]?.isConfidential == false
        model.update(\.talks, recompute: false) { $0.remove(id) }
        if hasCopies { model.removeCopies(of: ["conversations"]) }
    }

    /// Was diese Fassung nicht lesen kann, lässt sich nur zusammen löschen: Ein einzelnes hat hier keinen Namen.
    func deleteUnreadable(_ model: AppModel) {
        model.update(\.talks, recompute: false) { $0.removeUnreadable() }
        model.removeCopies(of: ["conversations"])
    }

    /// Löscht abgelaufene vertrauliche Gespräche, auch das offene und auch in den eigenen Daten, während die Beispiele zu sehen sind.
    /// Eine laufende Antwort zählt als Nutzung.
    func prune(_ model: AppModel, at now: Date? = nil) {
        model.pruneTalks(at: now ?? Self.now, answering: Set((Array(running.values) + [current]).filter(\.isBusy).map(\.id)))
        if current.stage.hasExpired(in: model.data.talks) {
            current.forget(); current = CoachGespraech(current.stage.plan)
            current.begin(note: "Dein vertrauliches Gespräch ist abgelaufen und gelöscht.")
        }
    }

    /// Im Gedächtnis steht etwas Neues oder Geändertes. Gespräche, in denen Claude denselben Satz vorgeschlagen hat, kennen es damit auch:
    /// Wird es später gelöscht, geht es mit ihnen nicht mehr hinaus.
    func know(_ lines: [Memory], _ model: AppModel) {
        var talks = model.data.talks
        if talks.know(lines) { model.update(\.talks, recompute: false) { $0 = talks } }
        for talk in [current] + running.values { talk.know(lines) }
    }

    /// Der Nutzer hat über einen Vorschlag entschieden oder etwas zurückgenommen. Das Gespräch dazu erfährt es mit der nächsten Frage.
    func noted(_ event: AppHint.Event, _ record: ChangeRecord, _ model: AppModel) {
        guard let hint = AppHint(event, record) else { return }
        for talk in [current] + running.values where talk.noted(hint, for: record.id, model) { return }
        guard let id = model.data.talks.sorted.first(where: { $0.items.contains { $0.parts?.contains(.change(record.id)) ?? false } })?.id else { return }
        model.update(\.talks, recompute: false) { $0.change(id) { $0.chat?.note(hint) } }
    }
}

/// Eine Antwort oder eine Suche im Netz wurde fertig, während das Blatt zu war.
struct FinishedAnswer: Equatable {
    enum End { case answered, failed, found, foundNothing, searchFailed }
    let id: UUID, end: End
    var text: String {
        switch end {
        case .answered: "Deine Antwort ist da. Du findest sie im Gespräch mit dem Assistenten."
        case .failed: "Auf deine letzte Frage kam keine Antwort. Woran es liegt, steht im Gespräch mit dem Assistenten."
        case .found: "Das Ergebnis deiner Suche im Netz ist da. Du findest es im Gespräch mit dem Assistenten."
        case .foundNothing: "Zu deiner Suche im Netz gibt es keine Quelle, die sich zeigen lässt. Die Frage steht im Gespräch mit dem Assistenten."
        case .searchFailed: "Deine Suche im Netz hat nicht geklappt. Woran es liegt, steht im Gespräch mit dem Assistenten."
        }
    }
}
extension FinishedAnswer.End {
    init(_ search: ResearchCard.State) {
        self = switch search { case .found: .found; case .nothing: .foundNothing; case .open, .searching, .cut, .declined, .failed: .searchFailed }
    }
}

extension CoachGespraech.Message {
    init(_ item: Conversation.Item) {
        self.init(id: item.id, role: item.isQuestion ? .user : .coach, text: item.text)
        if item.isQuestion { question = CoachGespraech.stored(item); return }
        state = item.isCut ? .stopped : .done
        note = item.note; calls = item.calls.compactMap(HelpLine.init); mainCalls = item.mainCalls.compactMap(HelpLine.init); reason = item.reason; change = item.change
        reply = item.parts.map { ChatReply(parts: $0, state: item.isCut ? .stopped : .done) }
        isOwn = item.isOwn; isEmergency = item.isEmergency
        research = item.research?.loaded
    }

    /// Was davon bleibt. Fragekarten und Fehlerkarten gehören nur zum Augenblick.
    var item: Conversation.Item {
        var item = Conversation.Item(id: id, isQuestion: role == .user, text: text)
        item.staysHere = role == .user && question?.outgoing == nil; item.isForeign = question?.isForeign ?? false; item.hasPhoto = question?.hasPhoto ?? false
        item.parts = reply?.parts; item.note = note; item.calls = calls.map(\.rawValue); item.mainCalls = mainCalls.map(\.rawValue); item.reason = reason; item.change = change
        item.isOwn = isOwn; item.isEmergency = isEmergency; item.research = research
        let hasFailed = if case .failed = reply?.state { true } else { false }
        item.isCut = role == .coach && (state != .done || hasFailed)
        return item
    }
}
