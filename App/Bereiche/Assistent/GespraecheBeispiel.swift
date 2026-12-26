#if DEBUG
import Foundation
import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Nur für Bilder und Tests: eine Liste mit jeder Art von Gespräch. Danach verhält sie sich wie die echte.
struct GespraecheBeispiel: View {
    @Environment(AppModel.self) private var model
    /// Kurz vor der Grenze, ab der alte wegfallen.
    var isNearlyFull = false
    /// Dazu zwei aus einer Fassung, die es noch nicht gibt.
    var hasUnreadable = false
    /// Dazu mehr Läufe eines Check-ins, als bleiben, und einer eines anderen.
    var hasRuns = false
    @State private var isFilled = false

    var body: some View {
        GespraecheView { _ in }.task(id: model.phase == .ready) {
            guard model.phase == .ready, !isFilled else { return }
            isFilled = true
            let now = Gespraeche.now
            let rows: [(hours: Double, question: String, answer: String)] = [
                (0, "Wie war mein Schlaf in dieser Woche?", "Du hast recht gleichmäßig geschlafen."), (0.2, "Was mache ich gegen Muskelkater?", "Bleib locker in Bewegung."),
                (26, "Welches Frühstück passt vor einem langen Lauf, wenn ich nur wenig Zeit habe?", "Ein Brötchen mit Honig reicht."), (80, "Warum bin ich nachmittags müde?", "Oft liegt es am kurzen Schlaf."),
                (400, "Plan für zehn Kilometer", "Dreimal pro Woche genügt."),
            ]
            let list: [Conversation] = rows.enumerated().map { index, row in
                var talk = Conversation(at: now.addingTimeInterval(-row.hours * 3600), lifetime: index == 1 ? .hour : nil, usesMemory: true, provider: .rules, isThorough: false, persona: .calm, sharing: "")
                talk.items = [Conversation.Item(isQuestion: true, text: row.question), Conversation.Item(isQuestion: false, text: row.answer)]
                talk.isPinned = index == 4; talk.isUnread = index == 0
                return talk
            }
            let more: [Conversation] = (0..<(isNearlyFull ? 160 : 0)).map { index in
                var talk = Conversation(at: now.addingTimeInterval(-Double(500 + index) * 3600), usesMemory: true, provider: .rules, isThorough: false, persona: .calm, sharing: "")
                talk.items = [Conversation.Item(isQuestion: true, text: "Frage \(index + 1)")]
                return talk
            }
            let morning = UUID(), week = UUID()
            let runs: [Conversation] = (0..<(hasRuns ? 13 : 0)).map { index in
                let isWeek = index == 12
                var talk = Conversation(at: now.addingTimeInterval(-(Double(index) * 24 + 1) * 3600), origin: .checkIn(isWeek ? week : morning), usesMemory: true, provider: .claude, isThorough: false, persona: .calm, sharing: "")
                talk.rename(isWeek ? "Woche" : "Morgen"); talk.isUnread = index == 0
                talk.items = [Conversation.Item(isQuestion: true, text: "Wie habe ich geschlafen?"), Conversation.Item(isQuestion: false, text: "Recht gleichmäßig.")]
                return talk
            }
            model.update(\.talks, recompute: false) { $0.removeAll() }
            if hasUnreadable, let strange = try? JSONDecoder().decode(ConversationList.self, from: Data(#"[{"id":"a"},{"id":"b"}]"#.utf8)) { model.update(\.conversations, recompute: false) { $0 = strange } }
            model.update(\.talks, recompute: false) { talks in for talk in list + more + runs { talks.put(talk) } }
        }
    }
}

/// Drei Zeilen, eine davon vom Assistenten. `isFull`: so viele, wie hineinpassen.
struct GedaechtnisBeispiel: View {
    @Environment(AppModel.self) private var model
    var isFull = false
    @State private var isFilled = false

    var body: some View {
        GedaechtnisView().task(id: model.phase == .ready) {
            guard model.phase == .ready, !isFilled else { return }
            isFilled = true
            let now = Date()
            let more = (0..<(isFull ? Memory.most - 3 : 0)).map { ("Läuft gern auf der Strecke Nummer \($0 + 1).", true) }
            model.update(\.memories, recompute: false) { book in
                book = MemoryBook()
                for (text, isOwn) in more + [("Trainiert am liebsten morgens.", false), ("Isst kein Fleisch.", true), ("Will im Herbst eine Radtour an der Küste machen und dafür langsam mehr Ausdauer aufbauen.", true)] {
                    _ = try? book.add(text, at: now, isOwn: isOwn)
                }
            }
        }
    }
}

/// Diagramme mit Lücken, mit wenigen Werten, über fünf Wochen und ohne genug Werte.
struct DiagrammBeispiele: View {
    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Space.l) {
                GespraechsDiagramm(request: ChartRequest(metric: .weight, from: DayKey.today.adding(-13), to: .today), touched: DayKey.today.adding(-6).start())
                GespraechsDiagramm(request: ChartRequest(metric: .vo2Max, from: DayKey.today.adding(-29), to: .today))
                GespraechsDiagramm(request: ChartRequest(metric: .recovery, from: DayKey.today.adding(-59), to: .today))
                GespraechsDiagramm(request: ChartRequest(metric: .vo2Max, from: DayKey.today.adding(-59), to: .today))
                GespraechsDiagramm(request: ChartRequest(metric: .vo2Max, from: DayKey.today.adding(-3), to: DayKey.today.adding(-1)))
            }
            .padding(Theme.Space.l)
        }
        .pageBackground(Theme.sleep)
    }
}

/// Ein gespeichertes Gespräch, wie es nach dem Laden aussieht. Start: `-pruefansicht gespraech -gespraech <Fall>`.
struct GespraechBeispiel: View {
    enum Fall: String { case notfall, notfallVertraulich, anbieter, freigaben, zuAlt, gemerktes, unterbrochen, abgelaufen, ungelesen }
    static let fall: Fall = {
        let args = Pruefansicht.arguments
        guard let i = args.firstIndex(of: "-gespraech"), args.indices.contains(i + 1) else { return .notfall }
        return Fall(rawValue: args[i + 1]) ?? .notfall
    }()

    @Environment(AppModel.self) private var model
    @State private var isFilled = false

    var body: some View {
        AssistentView().task(id: model.phase == .ready) {
            guard model.phase == .ready, !isFilled else { return }
            isFilled = true
            show(Self.fall)
        }
    }

    private func show(_ fall: Fall) {
        let isConfidential = [.notfallVertraulich, .abgelaufen].contains(fall), isEmergency = [.notfall, .notfallVertraulich].contains(fall)
        var talk = Conversation(at: Gespraeche.now.addingTimeInterval(-600), lifetime: isConfidential ? .hour : nil, usesMemory: true, provider: fall == .anbieter ? .rules : .claude, isThorough: false,
                                persona: .calm, sharing: fall == .freigaben ? "anders" : Gespraeche.sharing(model))
        let question = isEmergency ? "Ich habe starke Schmerzen in der Brust" : "Wie war mein Schlaf in dieser Woche?"
        var answer = Conversation.Item(isQuestion: false, text: "")
        if isEmergency {
            // Die echte Antwort der App, damit das Bild nie etwas anderes zeigt.
            RegelCoach.route(CoachGespraech.stored(Conversation.Item(isQuestion: true, text: question)), model: model) { priority, note in
                let text = RegelCoach.answer(priority).text
                answer.text = text; answer.note = note; answer.calls = HelpLine.offered(note: note, ownAnswer: text).map(\.rawValue)
                answer.mainCalls = RegelCoach.mainLines(priority, for: question, model: model).map(\.rawValue)
                answer.isOwn = true; answer.isEmergency = priority.isEmergency
            } coach: { _ in answer.text = "Kein Notfall erkannt" }
        } else if fall == .unterbrochen { answer.isCut = true } else { answer.parts = [.text("Du hast recht gleichmäßig geschlafen, nur am Wochenende etwas länger.")] }
        talk.items = [Conversation.Item(isQuestion: true, text: question), answer]
        talk.isUnread = fall == .ungelesen
        if fall != .zuAlt { talk.chat = ChatRecord(memories: fall == .gemerktes ? [Memory(number: 99, text: "Isst kein Fleisch.", date: Gespraeche.now, isOwn: true)] : []) }
        let new = talk
        model.update(\.talks, recompute: false) { $0.removeAll(); $0.put(new) }
        if fall != .ungelesen { Gespraeche.shared.open(new.id, model) }
        // Wie wenn die Frist abläuft, während das Gespräch offen ist.
        if fall == .abgelaufen { model.update(\.talks, recompute: false) { $0.remove(new.id) }; Gespraeche.shared.prune(model) }
    }
}

/// Löscht und wechselt die Daten, während eine Antwort läuft. Nur für den UI-Test (`-pruefansicht gespraechsprobe -eigene`, nachgestellter Server `angehalten`).
/// Das Ergebnis liegt außerhalb der Ansicht: Beim Wechsel der Daten baut die App alles neu auf.
struct Gespraechsprobe: View {
    @MainActor @Observable final class Ergebnis {
        static let shared = Ergebnis()
        fileprivate(set) var text = "läuft"
        fileprivate var hasStarted = false
    }

    @Environment(AppModel.self) private var model
    @State private var result = Ergebnis.shared

    var body: some View {
        Text.ganz("Probe: \(result.text)").padding().onChange(of: model.phase == .ready, initial: true) { _, isReady in
            guard isReady, !result.hasStarted else { return }
            result.hasStarted = true
            let model = model
            Task { result.text = await Self.run(model) ?? "sauber" }
        }
    }

    /// Lässt jede angehaltene Antwort durch, bis der Server fertig ist. Danach bleibt Zeit für alles, was nicht mehr ankommen darf.
    private static func untilOver() async {
        _ = await until { Halt.antwort.release(isKept: false); return !NachgestellterServer.isBusy }
        try? await Task.sleep(for: .seconds(2))
    }
    private static func until(_ isTrue: () -> Bool) async -> Bool {
        for _ in 0..<600 {
            if isTrue() { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    /// Stellt in einem neuen Gespräch eine Frage und wartet, bis der erste Text da ist.
    private static func begin(_ model: AppModel) async -> UUID? {
        Gespraeche.shared.startNew(.normal)
        Gespraeche.shared.ask(CoachFrage.allCases[0], model)
        return await hasText() ? Gespraeche.shared.current.id : nil
    }
    private static func hasText() async -> Bool {
        await until { let talk = Gespraeche.shared.current; return talk.isAnswering && talk.messages.last?.reply?.text.isEmpty == false }
    }

    /// `nil`: alles richtig, sonst der erste Fehler.
    private static func run(_ model: AppModel) async -> String? {
        let talks = Gespraeche.shared, silent = "keine Antwort"
        talks.isVisible = true; talks.prepare(for: model)

        guard let deleted = await begin(model) else { return silent }
        guard model.data.talks[deleted] != nil else { return "die Frage ist nicht gesichert" }
        talks.current.entry.text = "Noch nicht gesendet"
        talks.delete(deleted, model)
        guard talks.current.id != deleted, talks.current.entry.text == "Noch nicht gesendet" else { return "mit dem Gespräch verschwindet auch das Getippte" }
        talks.current.entry = CoachGespraech.Eingabe()
        guard let one = await begin(model), let two = await begin(model) else { return silent }
        await untilOver()
        guard model.data.talks[deleted] == nil else { return "das gelöschte Gespräch ist wieder da" }
        guard await until({ [one, two].allSatisfy { model.data.talks[$0]?.items.last?.isCut == false } }) else { return "von zwei Antworten fehlt eine" }

        guard let own = await begin(model) else { return silent }
        await model.setDemoMode(true); await untilOver()
        guard model.data.talks[own] == nil else { return "ein eigenes Gespräch steht in den Beispieldaten" }
        await model.setDemoMode(false)
        guard model.data.talks[own]?.items.last?.isCut == true else { return "das eigene Gespräch fehlt nach dem Wechsel" }

        // Dasselbe mit einem geladenen Gespräch, dazu „Nochmal versuchen“.
        talks.open(own, model)
        guard talks.current.failure?.remedies.contains(.retry) == true else { return "nach dem Laden fehlt „Nochmal versuchen“" }
        talks.current.retry(model)
        guard await hasText() else { return "der zweite Versuch bleibt aus" }
        await model.setDemoMode(true); await untilOver()
        guard model.data.talks[own] == nil else { return "ein geladenes Gespräch steht in den Beispieldaten" }
        await model.setDemoMode(false)
        guard model.data.talks[own]?.items.count == 2 else { return "das geladene Gespräch fehlt nach dem Wechsel" }

        // Verlassen, während die App noch einträgt: Danach darf das vertrauliche Gespräch nicht für immer als benutzt gelten.
        await model.setDemoMode(true)
        let coach = model.data.settings.coach
        model.update(\.settings, recompute: false) { $0.coach = .rules }
        talks.prepare(for: model); talks.startNew(.init(lifetime: .hour))
        let secret = talks.current.id
        talks.ask(following: "300 ml Wasser", model)
        guard talks.current.isAnswering else { return "das Eintragen war sofort fertig" }
        talks.startNew(.normal)
        guard await until({ model.data.talks[secret]?.items.last?.isCut == false }) else { return "das Eintragen wurde nicht fertig" }
        talks.prune(model, at: Gespraeche.now.addingTimeInterval(7200))
        guard model.data.talks[secret] == nil else { return "das vertrauliche Gespräch läuft nicht ab" }
        model.update(\.settings, recompute: false) { $0.coach = coach }
        await model.setDemoMode(false)
        talks.prepare(for: model)

        // Vertraulich bleibt innerhalb derselben Daten erhalten, geht aber nie zwischen Beispieldaten und eigenen mit.
        for isDemo in [true, false] {
            talks.startNew(.init(lifetime: .day))
            model.update(\.settings, recompute: false) { $0.thoroughModel.toggle() }
            talks.prepare(for: model)
            guard talks.current.lifetime == .day else { return "ein anderes Modell macht aus vertraulich normal" }
            await model.setDemoMode(isDemo); talks.prepare(for: model)
            guard talks.current.lifetime == nil else { return "vertraulich ging beim Wechsel der Daten mit" }
        }

        guard await begin(model) != nil else { return silent }
        talks.forgetAll(keepsPlan: false)
        await model.eraseAll(); await untilOver()
        return model.data.talks.isEmpty ? nil : "nach „Alles löschen“ ist noch ein Gespräch da"
    }
}
#endif
