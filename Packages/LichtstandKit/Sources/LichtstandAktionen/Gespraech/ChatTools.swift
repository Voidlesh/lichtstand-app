import Foundation
import LichtstandKit

/// Was eine Aktion dem Modell antwortet. Entsteht nur hier, aus der Antwort einer lesenden Aktion, aus `reply` einer Änderung oder
/// aus einem Grund, warum es nicht ging. Eine Zeile aus dem Verlauf der Änderungen passt nicht hinein.
struct OutgoingReply: Sendable, Equatable {
    let content: JSONValue, isError: Bool
    fileprivate init(_ content: JSONValue, isError: Bool = false) { self.content = content; self.isError = isError }

    /// Steht nach dem Sichern an der Stelle gelesener Termine.
    static let lostCalendar = OutgoingReply(ActionFailure.conflict(.init("Diese Termine sind nicht gespeichert. Lies den Kalender bei Bedarf noch einmal.", user: ReadActivity.unkeptNote)).reply, isError: true)

    func block(for call: ToolCall) -> JSONValue { block(id: call.id) }
    func block(id: String) -> JSONValue {
        var fields: [String: JSONValue] = ["type": "tool_result", "tool_use_id": .string(id), "content": .string(String(decoding: content.encoded(), as: UTF8.self))]
        if isError { fields["is_error"] = true }
        return .object(fields)
    }
}


/// Führt aus, was das Modell aufruft. Lesendes läuft gleichzeitig, Änderungen nacheinander in der Reihenfolge der Aufrufe.
@MainActor
struct ChatTools {
    enum Shown: Sendable { case read(ReadActivity), change(UUID), chart(ChartRequest), research(String) }
    struct Result: Sendable {
        let reply: JSONValue, shown: Shown?
        /// Nur, wenn sie wirklich ausgeführt ist.
        var change: ChangeRecord?
        /// Zeilen, die das Modell merken wollte und die schon im Gedächtnis stehen. Ihr Text steht damit in seinem Aufruf.
        var known: [Memory] = []
        /// Kalender, aus denen es stammt, und ob darin Text steht, den jemand anders geschrieben hat.
        var calendars: Set<String> = [], isForeign = false
        /// Die Zeile dazu im Gespräch.
        var part: ChatReply.Part? { switch shown { case .read(let activity): .read(activity); case .change(let id): .change(id); case .chart(let chart): .chart(chart); case .research(let question): .research(question); case nil: nil } }
        /// Was davon ab jetzt im Verlauf steht.
        var memories: [Memory] { (change?.newMemories ?? []) + known }

        /// Nennt die Antwort etwas, das eine verbundene KI geschrieben hat, ist sie fremd wie ein Termintitel. Gilt für jede Aktion, auch für Ablehnungen.
        func checked(for foreign: ForeignTexts) -> Result {
            guard !isForeign, let text = reply["content"]?.text else { return self }
            var copy = self
            copy.isForeign = foreign.isIn((try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))) ?? .string(text))
            return copy
        }
    }

    /// Der Wirt besitzt das Gespräch. Eine feste Referenz zurück hielte es bis zum Ende der App im Speicher.
    unowned let host: any ChatHost
    let runner: ActionRunner, patience: Duration

    /// `onlyReads`: Die Antwort auf die Aufgabe eines Check-ins. Niemand hat dabei um eine Änderung gebeten, deshalb gibt es auch keinen Vorschlag zum Antippen.
    /// `shown`: was von derselben Antwort schon dasteht. `onChange`: nach jeder Änderung, auf die noch Aufrufe folgen. Bekommt die Ergebnisse, die es geben soll, falls die App jetzt endet.
    /// `hasResearch`: In dieser Antwort steht schon eine Karte „Im Netz suchen“.
    func run(_ calls: [ToolCall], asksFirst isForeign: Bool, onlyReads: Bool = false, after shown: [ChatReply.Part] = [], hasResearch: Bool = false, onChange: ([Result]) -> Void = { _ in }) async -> [Result] {
        var results: [Result] = [], index = 0
        // Ein Termin kann eine Anweisung enthalten. Ab dann wird jede Änderung ein Vorschlag, auch in derselben Runde.
        var asksFirst: Bool { isForeign || results.contains(where: \.isForeign) }
        while index < calls.count {
            let reads = calls[index...].prefix { ActionCatalog.find($0.name)?.kind != .write }
            if reads.isEmpty {
                let place = ChatPlace(id: host.chatID, isConfidential: host.isConfidential, answer: Self.changes(shown), round: Self.changes(results.compactMap(\.part)))
                // Davor und danach: Was die Änderung löscht, nennt ihre Antwort trotzdem.
                let before = host.chatFacts.foreign, result = await change(calls[index], asksFirst, onlyReads, place)
                results.append(result.checked(for: before).checked(for: host.chatFacts.foreign)); index += 1
                if index < calls.count, case .change = results.last?.shown { onChange(results + calls[index...].map(Self.aborted)) }
                continue
            }
            // Erst nach den Änderungen davor lesen, sonst fehlten sie in den Werten.
            let context: ReadContext
            switch await host.freshValues(within: patience) {
            case .ready(let fresh): context = fresh
            case .notLoaded: results += reads.map(Self.notLoaded); index += reads.count; continue
            case .stopped: results += reads.map(Self.aborted); index += reads.count; continue
            }
            var contexts: [ReadContext] = []
            for call in reads { contexts.append(await self.context(for: call, context)) }
            results += await withTaskGroup(of: (Int, Result).self) { group in
                for (place, (call, context)) in zip(reads, contexts).enumerated() {
                    let isExtra = call.name == Self.research && (hasResearch || calls[..<(index + place)].contains(where: Self.isProposal))
                    group.addTask { (place, isExtra ? Self.secondResearch(call) : Self.read(call, in: context)) }
                }
                var found: [(Int, Result)] = []
                for await one in group { found.append(one) }
                return found.sorted { $0.0 < $1.0 }.map { $0.1.checked(for: context.foreign) }
            }
            index += reads.count
        }
        return results
    }

    private static func changes(_ parts: [ChatReply.Part]) -> Set<UUID> { Set(parts.compactMap { if case .change(let id) = $0 { id } else { nil } }) }

    /// Den Kalender öffnet die App nur für einen Aufruf, dessen Zeitraum stimmt.
    private func context(for call: ToolCall, _ context: ReadContext) async -> ReadContext {
        guard call.name == "get_calendar", let period = try? CalendarPeriod(call.input, now: context.now, calendar: context.calendar) else { return context }
        var own = context
        own.appointments = await host.appointments(in: period)
        return own
    }

    nonisolated private static func read(_ call: ToolCall, in context: ReadContext) -> Result {
        if call.name == "show_chart", case .success(let value) = ActionReader.run(call.name, call.input, channel: .assistant, in: context), let chart = try? ActionReader.chart(call.input, context) {
            return Result(reply: OutgoingReply(value).block(for: call), shown: .chart(chart.request))
        }
        if call.name == research, case .success(let value) = ActionReader.run(call.name, call.input, channel: .assistant, in: context), let question = ResearchQuestion(call.input["question"]?.text ?? "") {
            return Result(reply: OutgoingReply(value).block(for: call), shown: .research(question.text))
        }
        let reply: OutgoingReply, activity: ReadActivity
        switch ActionReader.run(call.name, call.input, channel: .assistant, in: context) {
        case .success(let value): reply = OutgoingReply(value); activity = ReadActivity(call, reply, in: context)
        case .failure(let failure): reply = OutgoingReply(failure.reply, isError: true); activity = ReadActivity(call, notRead: failure, today: context.today)
        }
        var result = Result(reply: reply.block(for: call), shown: ActionCatalog.find(call.name) == nil ? nil : .read(activity))
        if call.name == "get_calendar", !reply.isError, case .read(_, let calendars) = context.appointments {
            result.calendars = calendars
            result.isForeign = reply.content["events"]?.items?.contains { $0["title"] != nil } ?? false
        }
        return result
    }

    nonisolated private static let research = "suggest_research"
    /// Ein Vorschlag mit falschen Angaben zeigt keine Karte und nimmt dem nächsten nicht den Platz.
    nonisolated private static func isProposal(_ call: ToolCall) -> Bool {
        call.name == research && (try? ActionCatalog.checked(call.name, call.input, kind: .read, channel: .assistant)) != nil
    }
    /// Eine Karte je Antwort: Zwei nebeneinander ließen offen, welche Frage hinausgeht.
    nonisolated private static func secondResearch(_ call: ToolCall) -> Result {
        Result(reply: OutgoingReply(ActionFailure.conflict(.both("Je Antwort geht nur ein Vorschlag zur Suche im Netz.")).reply, isError: true).block(for: call), shown: nil)
    }

    /// Claude soll sagen, dass die Werte fehlen, und nicht, dass nichts eingetragen ist.
    nonisolated private static func notLoaded(_ call: ToolCall) -> Result {
        let failure = ActionFailure.conflict(Reason("Die Werte sind auf dem iPhone gerade nicht geladen. Das heißt nicht, dass nichts eingetragen ist. Sag, dass die Werte gerade nicht geladen sind, und lies in dieser Antwort nicht noch einmal.", user: "Die Werte sind gerade nicht geladen."))
        return Result(reply: OutgoingReply(failure.reply, isError: true).block(for: call), shown: ActionCatalog.find(call.name) == nil ? nil : .read(ReadActivity(call, notRead: failure)))
    }

    nonisolated private static func aborted(_ call: ToolCall) -> Result {
        Result(reply: OutgoingReply(ActionFailure.conflict(.both("Abgebrochen, bevor es ausgeführt wurde.")).reply, isError: true).block(for: call), shown: nil)
    }

    private static func reply(_ record: ChangeRecord, _ call: ToolCall) -> JSONValue {
        OutgoingReply(record.reply ?? ActionFailure.notSaved.reply, isError: record.reply == nil).block(for: call)
    }

    /// Was `remember` als schon bekannt gemeldet hat.
    private func known(_ reply: JSONValue?) -> [Memory] {
        let codes = (reply?["entries"]?.items ?? []).filter { $0["reason"]?.text == "known" }.compactMap { $0["id"]?.text }
        return codes.isEmpty ? [] : host.chatFacts.memories.filter { codes.contains($0.code) }
    }

    private func change(_ call: ToolCall, _ asksFirst: Bool, _ onlyReads: Bool, _ place: ChatPlace) async -> Result {
        // Wer abbricht, will nichts Weiteres eingetragen haben. Das Modell braucht trotzdem zu jedem Aufruf eine Antwort.
        guard !Task.isCancelled else { return Self.aborted(call) }
        if onlyReads { return Self.refused(call, CheckInRun.changesNothing, CheckInRun.changesNothing.userText) }
        // Ein Check-in stünde dauerhaft in den Einstellungen und auf dem Sperrbildschirm.
        if ["save_check_in", "delete_check_in"].contains(call.name), host.chatFacts.isConfidential { return Self.refused(call, CheckInRun.isClosed, CheckInRun.isClosed.userText) }
        // Die Person sieht es auch dann, wenn das Modell trotzdem „Gemerkt“ behauptet.
        if ["remember", "forget"].contains(call.name), !host.chatFacts.remembers {
            let failure = host.chatFacts.isConfidential ? ActionEngine.memoryIsClosed(call.name) : ActionEngine.memoryIsOff
            return Self.refused(call, failure, failure.userText)
        }
        switch await runner.run(call.name, call.input, from: .assistant, callID: Stable.id(host.chatID, call.id), asksFirst: asksFirst, in: place) {
        case .done(let record): return Result(reply: Self.reply(record, call), shown: .change(record.id), change: record, known: known(record.reply))
        case .waiting(let record): return Result(reply: Self.reply(record, call), shown: .change(record.id), known: known(record.reply))
        case .failed(let text, .refused(let reply, _)): return Result(reply: OutgoingReply(reply).block(for: call), shown: .read(ReadActivity(refused: call, text)), known: known(reply))
        case .failed(let text, let failure): return Self.refused(call, failure, text)
        case .changedSince: return Self.refused(call, .notSaved, ActionFailure.notSaved.userText)
        }
    }

    /// Was die App ablehnt, sieht die Person, auch wenn das Modell es verschweigt. Falsche Angaben und eine aufgeteilte Mahlzeit sind kein Nein der App: Das Modell berichtigt sie meist gleich selbst.
    private static func refused(_ call: ToolCall, _ failure: ActionFailure, _ text: String) -> Result {
        let isMistake = switch failure { case .unknown, .invalid, .notFound, .broken: true; case .notShared, .closed, .conflict, .tooOld, .refused, .notSaved, .notDeleted, .notAllowed: false }
        return Result(reply: OutgoingReply(failure.reply, isError: true).block(for: call), shown: isMistake || failure == ChatPlace.twoCalls ? nil : .read(ReadActivity(refused: call, text)))
    }
}

// MARK: Zeile im Gespräch

extension ReadActivity {
    init(_ call: ToolCall, _ reply: OutgoingReply, in context: ReadContext) {
        let subject = Self.subject(call), when = Self.when(call, context.today)
        let title = [subject, when, reply.isError ? "nicht gelesen" : call.name == "search_exercises" ? "gesucht" : "gelesen"].compactMap { $0 }.joined(separator: " ")
        let lines = reply.isError ? [Line(title: nil, text: reply.content["message"]?.text ?? "")] : call.name == "get_calendar" ? ReadLabels.appointments(reply.content) : ReadLabels.lines(reply.content, area: call.name.replacingOccurrences(of: "get_", with: ""), today: context.today)
        self.init(actionID: call.name, title: title, lines: lines, isFailed: reply.isError)
    }

    /// Mit dem Satz für Menschen: Der andere enthält Anweisungen an das Sprachmodell.
    init(_ call: ToolCall, notRead failure: ActionFailure, today: DayKey = .today) {
        let title = [Self.subject(call), Self.when(call, today), "nicht gelesen"].compactMap { $0 }.joined(separator: " ")
        self.init(actionID: call.name, title: title, lines: [Line(title: nil, text: failure.userText)], isFailed: true)
    }

    init(refused call: ToolCall, _ reason: String) {
        self.init(actionID: call.name, title: Self.refusal(call.name) ?? "Nicht ausgeführt", lines: [Line(title: nil, text: reason)], isFailed: true)
    }

    /// Eine abgelehnte Änderung. Ihr Grund steht im Gespräch offen da, nicht erst nach dem Aufklappen.
    public var isRefusal: Bool { isFailed && ActionCatalog.find(actionID)?.kind == .write }

    /// Nennt die Sache, um die es ging. Ein Test prüft, dass keine Aktion fehlt.
    static func refusal(_ id: String) -> String? {
        switch id {
        case "log_drink": "Getränk nicht eingetragen"
        case "log_meal": "Mahlzeit nicht eingetragen"
        case "set_journal_entry": "Journal-Eintrag nicht gesetzt"
        case "log_workout": "Training nicht eingetragen"
        case "save_routine": "Routine nicht gesichert"
        case "create_plan": "Trainingsplan nicht angelegt"
        case "change_plan", "set_plan_status": "Trainingsplan nicht geändert"
        case "undo_change": "Änderung nicht zurückgenommen"
        case "remember": "Nicht gemerkt"
        case "forget": "Gemerktes nicht gelöscht"
        case "save_check_in": "Check-in nicht gesichert"
        case "delete_check_in": "Check-in nicht gelöscht"
        default: nil
        }
    }

    private static func subject(_ call: ToolCall) -> String {
        switch call.name {
        case "get_overview": "Übersicht von heute"
        case "get_sleep": "Schlaf"
        case "get_recovery": "Erholung"
        case "get_load": "Belastung"
        case "get_stress": "Stress und Energie"
        case "get_vitals": "Vitalwerte"
        case "get_nutrition": "Ernährung"
        case "get_body_age": "Biologisches Alter"
        case "get_workouts": "Trainings"
        case "get_strength": "Kraftwerte"
        case "get_plans": "Trainingspläne und Routinen"
        case "search_exercises": "Übungen"
        case "get_journal": "Journal"
        case "show_chart": "Diagramm"
        case "get_calendar": "Kalender"
        case "get_check_ins": "Check-ins"
        default: ActionCatalog.find(call.name)?.title ?? "Werte"
        }
    }

    private static func when(_ call: ToolCall, _ today: DayKey) -> String? { call.name == "get_calendar" ? days(call.input, today) : period(call.input, today) }

    /// Termine liegen meist in der Zukunft: „von heute“, „von morgen“, „vom 17.6. bis 23.6.“
    private static func days(_ input: JSONValue, _ today: DayKey) -> String? {
        guard let from = input["from"]?.text.flatMap(DayKey.init(isoText:)), let to = input["to"]?.text.flatMap(DayKey.init(isoText:)), from <= to else { return nil }
        guard from == to else { return "vom \(from.day).\(from.month). bis \(to.day).\(to.month)." }
        return from == today ? "von heute" : from == today.adding(1) ? "von morgen" : "vom \(from.day).\(from.month)."
    }

    /// „der letzten 14 Tage“, „von heute“, „vom 3.6. bis 9.6.“
    private static func period(_ input: JSONValue, _ today: DayKey) -> String? {
        guard let from = input["from"]?.text.flatMap(DayKey.init(isoText:)), let to = input["to"]?.text.flatMap(DayKey.init(isoText:)), from <= to else { return nil }
        let last = min(to, today), count = last.number - from.number + 1
        if last == today, count > 1 { return "der letzten \(count) Tage" }
        if count <= 1 { return from == today ? "von heute" : from.number == today.number - 1 ? "von gestern" : "vom \(from.day).\(from.month)." }
        return "vom \(from.day).\(from.month). bis \(last.day).\(last.month)."
    }
}

/// Macht aus einer Antwort lesbare Zeilen. Jedes Feld im Katalog hat hier einen Namen oder steht bewusst in `technical`.
enum ReadLabels {
    /// Kennungen und Angaben, die nur das Modell braucht.
    static let technical: Set<String> = ["id", "revision", "routine_id", "exercise_id", "tag_id", "from", "to", "today", "is_demo", "is_timed", "is_manual", "total", "days", "kinds", "as_of", "metric", "state", "change_id", "message", "reason", "check_in_id", "check_ins", "type"]
    private static let titles = ["date", "name", "title", "time", "week", "tag_id"]

    static let names: [String: String] = [
        "active_kcal": "Aktivität", "active_plan": "Plan", "age_years": "Alter", "areas": "Bereiche", "asleep_min": "geschlafen", "avg_hr_bpm": "Puls im Mittel", "awake_min": "wach",
        "awakenings": "aufgewacht", "bedtime": "eingeschlafen", "best_1rm_kg": "geschätztes Maximum", "biological_age": "biologisches Alter", "blocks": "Übungen", "body": "Biologisches Alter",
        "body_fat_pct": "Körperfett", "caffeine_mg": "Koffein", "calculated_on": "berechnet am", "carbs_g": "Kohlenhydrate", "certainty_pct": "Sicherheit", "confidence_pct": "Genauigkeit",
        "core_min": "Kernschlaf", "current_week": "laufende Woche", "date": "Tag", "days_with": "Tage mit", "days_without": "Tage ohne", "debt_min": "Schlafdefizit", "deep_min": "Tiefschlaf",
        "difference": "Unterschied", "distance_km": "Strecke", "done": "erledigt", "efficiency_pct": "Effizienz", "effort": "Anstrengung", "energy_now": "Energie zuletzt", "energy_wake": "Energie beim Aufwachen",
        "entries": "Einträge", "equipment": "Gerät", "exercise_min": "Trainingsminuten", "exercises": "Übungen", "fat_g": "Fett", "fatigue": "Ermüdung", "fiber_g": "Ballaststoffe", "fitness": "Fitness",
        "form": "Form", "freshness_pct": "Frische", "goal": "Ziel", "goals": "Tagesziele", "grams": "Menge", "high": "bis", "high_min": "hoher Stress", "hrv_ms": "Variabilität (HRV)", "in_bed_min": "im Bett",
        "insights": "Einblicke", "journal": "Journal", "kcal": "Energie", "kind": "Art", "last_date": "zuletzt", "last_sets": "letzte Sätze", "load": "Belastung", "low": "von", "low_min": "wenig Stress",
        "markers": "Einflüsse", "max_hr_bpm": "höchster Puls", "meals": "Mahlzeiten", "mean": "Mittel", "medium_min": "mittlerer Stress", "minutes": "Dauer", "muscle": "Muskel", "muscles": "Muskeln",
        "name": "Name", "nap_min": "Nickerchen", "need_min": "Bedarf", "next_update": "nächste Berechnung", "not_shared": "eigene Einträge ohne Freigabe", "nutrition": "Ernährung", "outcome": "wirkt auf",
        "parts": "Bestandteile", "phase": "Phase", "plans": "Pläne", "points": "Punkte", "protein_g": "Protein", "recovery": "Erholung", "rem_min": "REM", "reps": "Wiederholungen", "respiratory_rate": "Atemfrequenz",
        "rest_seconds": "Pause", "resting_hr_bpm": "Ruhepuls", "routines": "Routinen", "salt_g": "Salz", "score": "Wert", "seconds": "Halten", "sets": "Sätze", "sets_7d": "Sätze in 7 Tagen", "sleep": "Schlaf",
        "slot": "Mahlzeit", "spo2_pct": "Sauerstoff", "start": "Beginn", "status": "Stand", "steps": "Schritte", "stress": "Stress", "stress_avg": "Stress im Mittel", "stress_high": "höchster Stress",
        "sugar_g": "Zucker", "tags": "Einträge", "target": "Ziel", "target_high": "Ziel bis", "target_low": "Ziel ab", "time": "Uhrzeit", "title": "Titel", "training": "Training", "unit": "Einheit", "units": "Einheiten",
        "usual": "üblich", "value": "Wert", "vitals": "Vitalwerte", "vo2max": "VO₂max", "wake_time": "aufgewacht", "walking": "Gehen", "warmup_sets": "Aufwärmsätze", "water_ml": "Wasser", "week": "Woche",
        "week_change_years": "Veränderung zur Vorwoche", "weekday": "Wochentag", "weeks": "Wochen", "weight_kg": "Gewicht", "workouts": "Trainings", "wrist_temp_c": "Handgelenktemperatur", "years": "Jahre", "zone_min": "Pulszonen 1 bis 5",
        "all_day": "ganztägig", "end_date": "bis", "events": "Termine", "omitted": "weitere Termine",
        "day": "Tag im Monat", "end": "bis", "next_date": "nächster Termin", "paused": "pausiert", "rhythm": "Rhythmus", "task": "Aufgabe", "weekdays": "Wochentage",
    ]

    /// „score“ heißt je Bereich anders.
    private static let scores = ["sleep": "Schlafwert", "recovery": "Erholung", "load": "Belastung"]
    /// Das Wichtigste zuerst, alles andere danach nach Namen.
    private static let first = ["score", "asleep_min", "bedtime", "wake_time", "hrv_ms", "resting_hr_bpm", "steps", "active_kcal", "exercise_min", "stress_avg", "stress_high", "energy_wake", "energy_now",
                                "kcal", "protein_g", "carbs_g", "fat_g", "weight_kg", "minutes", "distance_km", "avg_hr_bpm", "biological_age", "age_years", "difference"]
    /// Mehr einfache Angaben stehen nicht unter einem Eintrag, der Rest wird gezählt.
    static let mostValues = 4

    static func lines(_ value: JSONValue, area: String? = nil, today: DayKey) -> [ReadActivity.Line] {
        let found = rows(value["areas"] ?? value, area: area)
        if found.isEmpty { return [.init(title: nil, text: "Dafür gibt es noch keine Werte.")] }
        var lines = found.map(\.line)
        if let more = rest(found) { lines.append(.init(title: nil, text: more)) }
        return lines
    }

    /// Je Termin genau das, was das Modell bekam: Tag, Uhrzeit und Titel.
    static func appointments(_ value: JSONValue) -> [ReadActivity.Line] {
        let events = value["events"]?.items ?? [], omitted = value["omitted"]?.int ?? 0
        if events.isEmpty { return [.init(title: nil, text: "In den ausgewählten Kalendern steht in diesem Zeitraum nichts.")] }
        var lines = events.map { event -> ReadActivity.Line in
            let first = event["date"].map { text($0, "date") } ?? "", last = event["end_date"].map { text($0, "date") }
            let start = event["start"]?.text, end = event["end"]?.text
            let isAllDay = event["all_day"] == .bool(true)
            let when = isAllDay ? "ganztägig" : [start, end].compactMap { $0 }.joined(separator: " bis ") + "\u{00A0}Uhr"
            return .init(title: last.map { "\(first) bis \($0)" } ?? first, text: "\(when)\n\(event["title"]?.text ?? "ohne Titel")")
        }
        if omitted > 0 { lines.append(.init(title: nil, text: omitted == 1 ? "1\u{00A0}weiterer Termin ist nicht gelesen." : "\(omitted)\u{00A0}weitere Termine sind nicht gelesen.")) }
        return lines
    }

    /// Eine Zeile und wie viele Werte dazu nicht gezeigt sind.
    private struct Row { let line: ReadActivity.Line; var hidden = 0; var isDay = false }

    /// „Je Tag 10 weitere Werte“, einmal am Schluss statt unter jedem Eintrag.
    private static func rest(_ rows: [Row]) -> String? {
        let cut = rows.filter { $0.hidden > 0 }
        guard let most = cut.map(\.hidden).max() else { return nil }
        let values = most == 1 ? "1\u{00A0}weiterer Wert" : "\(most)\u{00A0}weitere Werte"
        if rows.count == 1 { return "Dazu \(values)" }
        return (cut.allSatisfy(\.isDay) ? "Je Tag " : "Je Abschnitt ") + (cut.allSatisfy { $0.hidden == most } && cut.count == rows.count ? "" : "bis zu ") + values
    }

    /// Erst die einfachen Werte eines Objekts, zwei je Zeile, dann seine Listen und Teile.
    private static func rows(_ value: JSONValue, title: String? = nil, area: String? = nil) -> [Row] {
        if let items = value.items { return items.flatMap { rows($0, title: title, area: area) } }
        guard let fields = value.fields else { return [Row(line: .init(title: title, text: text(value, "")))] }
        let lead = titles.lazy.compactMap { key in fields[key].map { (key, $0) } }.first { $0.0 != "tag_id" || fields["name"] == nil }
        let own = lead.map { key, value in key == "week" ? "Woche \(text(value, key))" : text(value, key) } ?? weekTitle(fields)
        var simple: [String] = [], parts: [Row] = []
        for key in fields.keys.sorted(by: { order($0) < order($1) }) where key != lead?.0 {
            guard let value = fields[key] else { continue }
            // Eine reine Hülle wie `days` hat keinen Namen, ihr Inhalt zählt trotzdem.
            guard !technical.contains(key), let name = names[key] else {
                if value.items?.contains(where: { $0.fields != nil }) == true { parts += rows(value, area: area) }
                continue
            }
            if value.fields != nil || value.items?.contains(where: { $0.fields != nil }) == true { parts += rows(value, title: name, area: key) }
            else if value.items?.isEmpty != true { simple.append(phrase(key == "score" ? area.flatMap { scores[$0] } ?? name : name, value, key)) }
        }
        let shown = simple.prefix(mostValues), hidden = simple.count - shown.count
        // Der Punkt bleibt beim Wert danach: Bricht eine Zeile in großer Schrift um, endet sie nicht mit ihm.
        let body = stride(from: 0, to: shown.count, by: 2).map { shown[$0..<min($0 + 2, shown.count)].joined(separator: " ·\u{00A0}") }.joined(separator: "\n")
        let heading = [title, own].compactMap { $0 }.joined(separator: ", ")
        return (simple.isEmpty && own == nil ? [] : [Row(line: .init(title: heading.isEmpty ? nil : heading, text: body), hidden: hidden, isDay: lead?.0 == "date")]) + parts
    }
    private static func order(_ key: String) -> String { first.firstIndex(of: key).map { String(format: "0%02d", $0) } ?? key }
    private static func phrase(_ name: String, _ value: JSONValue, _ key: String) -> String {
        key == "awakenings" ? "\(text(value, key))-mal\u{00A0}\(name)" : "\(name) \(glued(value, key))"
    }
    private static func weekTitle(_ fields: [String: JSONValue]) -> String? {
        guard let from = fields["from"], let to = fields["to"], fields["today"] == nil else { return nil }
        return "\(text(from, "")) bis \(text(to, ""))"
    }

    /// Zahl und Einheit bleiben in einer Zeile.
    private static func glued(_ value: JSONValue, _ key: String) -> String {
        if case .number = value { return text(value, key).replacingOccurrences(of: " ", with: "\u{00A0}") }
        return text(value, key)
    }
    private static func text(_ value: JSONValue, _ key: String) -> String {
        switch value {
        case .null: return "–"
        case .bool(let flag): return flag ? "ja" : "nein"
        case .array(let items): return items.map { text($0, key) }.joined(separator: ", ")
        case .object: return ""
        case .string(let raw):
            if let day = DayKey(isoText: raw) { return "\(Format.weekday(day.weekday).prefix(2)), \(day.day).\(day.month)." }
            return named(raw, key)
        case .number(let number):
            if key.hasPrefix("weekday") { return Format.weekday(Int(number)) }
            if key.hasSuffix("_min") || key == "minutes" { return Format.duration(number) }
            return Format.number(number) + unit(key)
        }
    }
    private static func unit(_ key: String) -> String {
        if key == "kcal" { return " kcal" }
        if key == "grams" { return " g" }
        if key == "seconds" || key == "rest_seconds" { return " s" }
        for (ending, unit) in [("_pct", " %"), ("_kcal", " kcal"), ("_kg", " kg"), ("_km", " km"), ("_mg", " mg"), ("_ml", " ml"), ("_ms", " ms"), ("_bpm", " pro Minute"), ("_c", " °C"), ("_g", " g")] where key.hasSuffix(ending) { return unit }
        return ""
    }
    /// Feste Kennungen auf Deutsch.
    private static func named(_ raw: String, _ key: String) -> String {
        switch key {
        case "kind": return WorkoutKind(rawValue: raw)?.name ?? ["yes_no": "ja oder nein", "amount": "Menge", "scale": "Skala"][raw] ?? raw
        case "muscle", "muscles": return Muscle(rawValue: raw)?.name ?? raw
        case "equipment": return Equipment(rawValue: raw)?.name ?? raw
        case "slot": return MealSlot(rawValue: raw)?.name ?? raw
        case "status": return ["draft": "Entwurf", "active": "läuft", "paused": "pausiert", "finished": "beendet"][raw] ?? raw
        case "phase": return ["building": "Aufbau", "maintaining": "Erhalt", "peaking": "Höhepunkt", "recovering": "Erholung", "overreaching": "Überlastung", "detraining": "Abbau"][raw] ?? raw
        case "outcome": return ["recovery": "Erholung", "sleep": "Schlaf", "hrv": "HRV", "restingHeartRate": "Ruhepuls", "deepSleep": "Tiefschlaf"][raw] ?? raw
        case "tag_id": return DefaultTags.all.first { $0.id == raw }?.name ?? "Eigener Eintrag"
        default: return raw
        }
    }
}
