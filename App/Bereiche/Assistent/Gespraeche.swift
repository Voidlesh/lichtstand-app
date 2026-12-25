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
    /// Ob im Eingabefeld schon etwas steht.
    @ObservationIgnored var hasDraft = false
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
        Date().addingTimeInterval(Pruefansicht.clockShift)
        #else
        Date()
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
            // Ein anderes Modell gilt ab dem nächsten Gespräch, laufende Antworten bleiben dabei.
            if old == new { startNew(current.stage.plan) } else { forgetAll(keepsPlan: old.isDemo == new.isDemo) }
        }
        basis = new
    }

    /// `plan` ohne Vorgabe: Jede Stelle sagt, ob das neue vertraulich bleibt.
    func startNew(_ plan: ConversationStage.Plan) { leave(); current = CoachGespraech(plan) }

    func open(_ id: UUID, _ model: AppModel) {
        guard id != current.id else { return seen(model) }
        leave()
        if let live = running.removeValue(forKey: id) { current = live } else if let stored = model.data.talks[id] {
            current = CoachGespraech(stored, isDemo: model.data.settings.demoMode)
            if continuation(model) == .possible { current.offerRetry(model) }
        }
        seen(model)
    }

    private func leave() { if current.isBusy { running[current.id] = current } }

    /// Bricht alles ab. Gespeicherte Gespräche bleiben. `keepsPlan` ist nur falsch, wenn danach andere Daten da sind.
    func forgetAll(keepsPlan: Bool) {
        for talk in running.values { talk.forget() }
        current.forget()
        running = [:]; current = CoachGespraech(keepsPlan ? current.stage.plan : .normal)
    }

    /// Beginnt neu und liefert, was dafür ins Eingabefeld gehört. Ein vertrauliches Gespräch bleibt vertraulich.
    func restart(_ model: AppModel) -> CoachQuestion? {
        let old = current, next = old.rest(model), question = old.messages.last { $0.role == .user }?.question
        startNew(old.stage.plan)
        current.begin(after: next)
        return next.draft.isEmpty ? nil : question
    }

    // MARK: Fragen

    /// Ob das offene Gespräch weitergehen kann. Ein neues immer.
    func continuation(_ model: AppModel, of other: CoachGespraech? = nil) -> Conversation.Continuation {
        let talk = other ?? current
        guard talk.stage.begun != nil, let stored = model.data.talks[talk.id] else { return .possible }
        return stored.continuation(provider: model.coach, sharing: Self.sharing(model), memories: model.data.sharedMemories, now: Self.now)
    }

    func ask(_ question: CoachQuestion, _ model: AppModel) { room(model); current.ask(question, model: model) }
    func ask(_ question: CoachFrage, _ model: AppModel) { room(model); current.ask(question, model: model) }
    func ask(following question: String, _ model: AppModel) { room(model); current.ask(following: question, model: model) }
    /// Passt das offene nicht mehr, beginnt ein neues. War es vertraulich, ist es das neue auch.
    private func room(_ model: AppModel) {
        guard continuation(model) != .possible else { return }
        startNew(current.stage.plan)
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
        if id == current.id { current.forget(); current = CoachGespraech(current.stage.plan) }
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
        case .foundNothing: "Deine Suche im Netz ergab nichts mit einer Quelle, die sich zeigen lässt. Die Frage steht im Gespräch mit dem Assistenten."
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
        note = item.note; calls = item.calls.compactMap(HelpLine.init); reason = item.reason; change = item.change
        reply = item.parts.map { ChatReply(parts: $0, state: item.isCut ? .stopped : .done) }
        isOwn = item.isOwn; isEmergency = item.isEmergency
        research = item.research?.loaded
    }

    /// Was davon bleibt. Fragekarten und Fehlerkarten gehören nur zum Augenblick.
    var item: Conversation.Item {
        var item = Conversation.Item(id: id, isQuestion: role == .user, text: text)
        item.staysHere = role == .user && question?.outgoing == nil; item.isForeign = question?.isForeign ?? false
        item.parts = reply?.parts; item.note = note; item.calls = calls.map(\.rawValue); item.reason = reason; item.change = change
        item.isOwn = isOwn; item.isEmergency = isEmergency; item.research = research
        let hasFailed = if case .failed = reply?.state { true } else { false }
        item.isCut = role == .coach && (state != .done || hasFailed)
        return item
    }
}
