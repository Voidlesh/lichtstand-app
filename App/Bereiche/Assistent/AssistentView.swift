import Accessibility
import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Gespräch mit Lichtstand.
struct AssistentView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var talk = CoachGespraech.shared
    @State private var showsSettings = false
    @State private var showsSetup = false
    @State private var draft = ""
    /// Mitgebrachte Frage, die auf das Ende einer laufenden Antwort wartet.
    @State private var pending: CoachQuestion?
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var isTyping: Bool
    /// Sichtbare Höhe des Gesprächs und gemessene Höhen: der Fragen je Frage, der Notrufblöcke je Antwort.
    @State private var visibleHeight: CGFloat = 0
    @State private var heights: [UUID: CGFloat] = [:]
    @State private var failureHeight: CGFloat = 0
    private static let failureID = UUID()
    /// Zählt mit, wie oft in dieser Runde gerollt wurde und ob sie zur Ruhe gekommen ist.
    @State private var scrolling = ChatScroll.Round()

    init() {}

    private var provider: AppSettings.CoachProvider { model.coach }

    var body: some View {
        #if DEBUG
        let _ = RollZaehler.shared.drewConversation()
        #endif
        NavigationStack {
            content.unterLeisteAusblenden()
                .safeAreaInset(edge: .bottom, spacing: 0) { input }
                .umbruchwache()
                #if DEBUG
                .overlay(alignment: .topLeading) { RollZaehlerAnzeige() }
                #endif
                .pageBackground(Theme.sleep, trailing: Theme.load, strength: 0.26)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { barItems }
                .navigationDestination(isPresented: $showsSettings) { CoachEinstellungenView() }
        }
        .sheet(isPresented: $showsSetup) { ClaudeEinrichtung { talk.allowRetry() } }
        .onAppear { talk.prepare(for: model); takeQuestion() }
        .onChange(of: router.question) { takeQuestion() }
        .onChange(of: showsSettings) { talk.prepare(for: model); askPending() }
        .onChange(of: talk.returned) { if let question = talk.returned, trimmed.isEmpty { draft = question.text } }
        .onChange(of: talk.isAnswering) { _, answering in
            guard !answering else { return }
            if let last = talk.messages.last, last.role == .coach { announce(last.spoken) }
            askPending()
        }
        .onChange(of: talk.failure) {
            if let failure = talk.failure { announce([talk.failureNote, failure.message].compactMap { $0 }.joined(separator: " ")) }
        }
        .onChange(of: talk.messages.count) {
            // Antworten ohne Sprachmodell und Vorrangfälle sind sofort da, `isAnswering` ändert sich dabei nicht.
            if let last = talk.messages.last, last.role == .coach, last.state == .done, last.isOwn { announce(last.spoken) }
        }
    }

    private func announce(_ text: String) { if !text.isEmpty { AccessibilityNotification.Announcement(text).post() } }

    // MARK: Fragen

    private var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func takeQuestion() {
        guard let question = router.question else { return }
        router.question = nil
        pending = question
        askPending()
    }

    /// Stellt die mitgebrachte Frage, sobald keine Antwort mehr läuft. Nichts steht davor: Fehlt dem gewählten Sprachmodell noch etwas,
    /// sagt das Gespräch das unter der Frage, und was das iPhone nicht verlassen darf, beantwortet es gleich selbst.
    /// Nur solange die Einstellungen offen sind, wartet sie. Danach beginnt bei neuem Anbieter ein neues Gespräch.
    private func askPending() {
        guard let question = pending, !talk.isAnswering, !showsSettings else { return }
        pending = nil
        talk.ask(question, model: model)
    }

    private func send() {
        // Unverändert zurückgekommen bleibt sie, was sie war.
        let question = talk.returned.flatMap { $0.text == trimmed ? $0 : nil } ?? CoachQuestion(typed: trimmed)
        draft = ""
        // Die Tastatur gäbe sonst zu wenig Höhe für Frage und Hilfe.
        isTyping = false
        talk.ask(question, model: model)
    }

    /// Was die App nach einem Fehler anbietet.
    private func help(_ remedy: ServerProblem.Remedy) {
        switch remedy {
        case .retry: if let question = talk.returned { if trimmed == question.text { draft = "" }; talk.ask(question, model: model) } else { talk.retry(model) }
        case .newChat: draft = talk.restart(model)
        case .withoutClaude:
            if trimmed == talk.returned?.text { draft = "" }
            talk.answerWithoutClaude(model)
        case .signIn: showsSetup = true
        case .settings: showsSettings = true
        }
    }

    // MARK: Aufbau

    @ToolbarContentBuilder private var barItems: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("Neues Gespräch", systemImage: "square.and.pencil") { talk.reset() }.disabled(talk.messages.isEmpty)
            Button("Assistent einstellen", systemImage: "slider.horizontal.3") { showsSettings = true }
        }
    }

    @ViewBuilder private var content: some View {
        if !talk.messages.isEmpty || talk.failure != nil { conversation }
        else if provider == .onDevice, let reason = GeraeteCoach.unavailableReason {
            blocked(reason)
        } else { start }
    }

    private func blocked(_ reason: String) -> some View {
        ScrollView {
            VStack(spacing: Theme.Space.xl) {
                AssistentKopf(size: 92)
                EmptyNote(symbol: "iphone.slash", title: "Sprachmodell nicht verfügbar", text: reason)
                // Kein Glas: Unter `unterLeisteAusblenden()` sähe es seinen Hintergrund nicht.
                Button("Anderes Sprachmodell wählen") { showsSettings = true }.buttonStyle(GleicherKnopf())
            }
            .padding(Theme.Space.l)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    /// Kugel und Begrüßung in der Mitte, die Fragekarten direkt über dem Eingabefeld.
    private var start: some View {
        GeometryReader { geo in
            ScrollView {
                if isTyping {
                    // Unten ragt der Übergang der Eingabe herein, dort wäre Text kaum zu lesen.
                    typingStart.frame(height: max(geo.size.height - Theme.Space.m - Theme.Space.xl, 0)).padding(.top, Theme.Space.m).padding(.bottom, Theme.Space.xl)
                } else {
                    VStack(spacing: Theme.Space.xl) {
                        Spacer(minLength: 0)
                        VStack(spacing: 0) {
                            AssistentKopf(size: typeSize.isAccessibilitySize ? 72 : 136, note: provider.answerNote)
                            if provider == .rules { modelLine }
                        }
                        .padding(.horizontal, Theme.Space.xl)
                        Spacer(minLength: 0)
                        AssistentFragen { talk.ask($0, model: model) }
                        if model.needsHealthAccess {
                            HealthZugriffHinweis(text: "Ohne Apple Health kennt Lichtstand deine Messwerte nicht und kann das meiste nur allgemein beantworten.").padding(.horizontal, Theme.Space.l)
                        }
                    }
                    .padding(.vertical, Theme.Space.m).frame(minHeight: geo.size.height)
                }
            }
            // Mit Tastatur immer beweglich: Ein Wischen nach unten schließt sie.
            .scrollBounceBehavior(isTyping ? .always : .basedOnSize).scrollDismissesKeyboard(.interactively)
        }
    }

    /// Mit Tastatur steht nur da, was ganz hineinpasst. Zuerst fallen Kugel und Fragekarten weg, dann der Satz, in der größten Schrift zuletzt alles.
    private var typingStart: some View {
        ViewThatFits(in: .vertical) {
            typingPage(AssistentKopf(size: 72, note: provider.answerNote), showsQuestions: true)
            typingPage(AssistentKopf(note: provider.answerNote), showsQuestions: true)
            typingPage(AssistentKopf(size: 72, note: provider.answerNote), showsQuestions: false)
            typingPage(AssistentKopf(note: provider.answerNote), showsQuestions: false)
            typingPage(AssistentKopf(), showsQuestions: false)
            typingPage(AssistentKopf(showsDate: false), showsQuestions: false)
            Color.clear
        }
    }

    private func typingPage(_ head: AssistentKopf, showsQuestions: Bool) -> some View {
        VStack(spacing: Theme.Space.xl) {
            Spacer(minLength: 0)
            head.padding(.horizontal, Theme.Space.xl)
            Spacer(minLength: 0)
            if showsQuestions { AssistentFragen { talk.ask($0, model: model) } }
        }
    }

    /// Nach dem Absenden steht die Frage oben, darunter Hinweis, Nummern und der Anfang der Antwort.
    private var conversation: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    ForEach(talk.messages) { message in
                        let isLast = message.id == talk.messages.last?.id
                        VStack(alignment: .leading, spacing: Theme.Space.xl) {
                            // Von einer gescheiterten Antwort ohne Inhalt bliebe nur eine Lücke vor der Fehlerkarte.
                            if !message.isBlank { NachrichtZeile(message: message) { if let new = changed($0, heights[message.id]) { heights[message.id] = new } } }
                            if isLast, talk.failure == nil, !message.isEmergency, !message.suggestions.isEmpty {
                                AssistentFragen(questions: message.suggestions) { talk.ask($0, model: model) }.padding(.horizontal, -Theme.Space.l)
                            }
                            // Innerhalb der gefüllten Höhe, sonst läge die Karte unter dem sichtbaren Bereich.
                            if isLast, message.role == .coach { failureCard }
                        }
                        // Die letzte Antwort füllt den Rest der Höhe, sonst kann ihre Frage nicht nach oben rollen.
                        .frame(minHeight: isLast && message.role == .coach ? restHeight : nil, alignment: .top)
                    }
                    if talk.messages.last?.role != .coach { failureCard }
                }
                .padding(Theme.Space.l)
            }
            .scrollDismissesKeyboard(.interactively)
            // Höhe ohne Kopfleiste, Eingabe und Tastatur.
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if let new = changed($0, visibleHeight) { visibleHeight = new } }
            .onScrollPhaseChange { _, phase in if phase == .interacting { scrolling.settle(turn) } }
            // Solange sich Höhe oder Messwerte ändern, etwa weil die Tastatur noch geht, wird neu entschieden.
            .task(id: layout) {
                #if DEBUG
                RollZaehler.shared.moved(turn: turn, layout: layout)
                #endif
                guard scrolling.isOpen(turn) else { return }
                try? await Task.sleep(for: .milliseconds(100))
                // Wer in dieser Zeit selbst rollt, wird nicht mehr bewegt.
                guard !Task.isCancelled, let target = scrollTarget, scrolling.roll(turn) else { return }
                #if DEBUG
                RollZaehler.shared.roll()
                #endif
                withAnimation(reduceMotion ? nil : .default) { reader.scrollTo(target.id, anchor: target.anchor) }
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { scrolling.settle(turn) }
            }
        }
    }

    private var lastQuestion: CoachGespraech.Message? { talk.messages.last { $0.role == .user } }

    /// Mit der Zahl der Nummern: Kommt die Hilfe erst nach einer abgelehnten Eintragung dazu, wird auch nach der Ruhe neu gerollt.
    private var turn: String { "\(talk.messages.last?.id.uuidString ?? "") \(talk.failure != nil) \(talk.messages.last?.calls.count ?? 0)" }

    /// Alles, wovon das Rollziel abhängt.
    private var layout: [String] {
        let measured = [lastQuestion?.id, talk.messages.last?.id].map { $0.flatMap { heights[$0] } ?? 0 }
        return [turn] + ([visibleHeight, failureHeight] + measured).map { "\(Int($0))" }
    }

    /// Nach „Antwort ohne Claude“ stehen zwei Antworten unter einer Frage.
    private var isSecondAnswer: Bool { talk.messages.suffix(2).map(\.role) == [.coach, .coach] }
    /// Neue Höhe, oder `nil`, wenn sie praktisch gleich ist. Jedes Schreiben zeichnete das Gespräch neu.
    private func changed(_ measured: CGFloat, _ old: CGFloat?) -> CGFloat? {
        let new = CGFloat(ChatScroll.height(Double(measured), after: Double(old ?? 0)))
        return new == old ? nil : new
    }

    private var restHeight: CGFloat {
        let question = isSecondAnswer ? 0 : (lastQuestion.flatMap { heights[$0.id] } ?? 0) + Theme.Space.xl
        return max(0, visibleHeight - question - 2 * Theme.Space.l)
    }

    /// Die Frage. Passt die Hilfe darunter nicht mehr ganz hin, die Hilfe. Karten und Text einer laufenden Antwort zählen nicht mit: Sie wächst nach unten, ohne dass etwas springt.
    private var scrollTarget: Rollziel? {
        let last = talk.messages.last, failed = talk.failureNote != nil
        // Ohne Netz ist die Frage wieder im Feld, darüber steht höchstens eine ältere Antwort.
        if failed, talk.returned != nil { return Rollziel(id: Self.failureID) }
        if talk.failure != nil, !failed, last?.calls.isEmpty ?? true { return Rollziel(id: Self.failureID, anchor: nil) }
        if isSecondAnswer, let last { return Rollziel(id: last.id) }
        guard let question = lastQuestion else { return nil }
        let reply = last.flatMap { $0.role == .coach && !$0.calls.isEmpty ? $0 : nil }
        let help = failed ? failureHeight : reply.flatMap { heights[$0.id] }
        switch ChatScroll.target(visible: Double(visibleHeight), question: Double(heights[question.id] ?? 0), help: help.map(Double.init), gaps: Double(Theme.Space.xl + Theme.Space.l)) {
        case .question: return Rollziel(id: question.id)
        case .help: return Rollziel(id: failed ? Self.failureID : reply?.id ?? question.id)
        }
    }

    @ViewBuilder private var failureCard: some View {
        if let failure = talk.failure {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                if let note = talk.failureNote { Notrufblock(note: note, calls: HelpLine.allCases) }
                FehlerKarte(failure: failure, help: help)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if let new = changed($0, failureHeight) { failureHeight = new } }
            .id(Self.failureID)
        }
    }

    private var input: some View {
        VStack(spacing: Theme.Space.m) {
            if showsStrip {
                AssistentVorschlaege(isDisabled: talk.isAnswering) { talk.ask($0, model: model) }
                    .accessibilityElement(children: .contain).accessibilityIdentifier("vorschlaege")
            }
            if talk.restartNote != nil || talk.carry != nil, !hidesExtras, !talk.isAnswering { restartLine }
            AssistentEingabe(draft: $draft, isTyping: $isTyping, isAnswering: talk.isAnswering, send: { send() }, stop: { talk.stop() }).padding(.horizontal, Theme.Space.l)
            // Immer allein in der Zeile: Daneben läse sich jeder andere Text in sie hinein.
            Notrufzeile.talk.padding(.top, -Theme.Space.m)
        }
        .padding(.top, Theme.Space.m)
        .accessibilityElement(children: .contain).accessibilityIdentifier("eingabe")
        .leistenGrund()
    }

    /// Vorschläge weichen im Notfall immer, sonst bei sehr großer Schrift, wenn die Hilfe den Platz braucht.
    private var hidesExtras: Bool {
        guard let last = talk.messages.last else { return false }
        return last.isEmergency || typeSize.isAccessibilitySize && !last.calls.isEmpty
    }

    /// Unter einer Antwort mit eigenen Fragekarten wäre die Leiste doppelt.
    private var showsStrip: Bool { talk.failure == nil && !hidesExtras && talk.messages.last.map { $0.suggestions.isEmpty } ?? false }

    /// Was aus dem beendeten Gespräch bleibt: Erledigtes und das Ende der letzten Antwort, das sich weglassen lässt.
    private var restartLine: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if let note = talk.restartNote {
                Label { Text(note).foregroundStyle(Theme.text) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent) }
            }
            if talk.carry != nil {
                HStack(spacing: Theme.Space.s) {
                    Label("Das Ende der letzten Antwort geht mit deiner Frage mit.", systemImage: "text.quote").foregroundStyle(Theme.textSoft)
                    Spacer(minLength: 0)
                    Button { talk.carry = nil } label: { Text("Weglassen").fontWeight(.semibold).underline().foregroundStyle(Theme.text) }.buttonStyle(TextButtonStyle(alignment: .trailing))
                }
            }
        }
        .font(.footnote).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Theme.Space.l)
    }

    /// Nur auf der Startseite. Im Gespräch führt der Regler oben rechts dorthin.
    private var modelLine: some View {
        Button { showsSettings = true } label: {
            Text("Ausführlicher mit Sprachmodell").font(.footnote.weight(.semibold)).underline().foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(TextButtonStyle()).accessibilityHint("Öffnet die Auswahl")
    }
}

private extension CoachGespraech.Message {
    /// Claude ist gescheitert, bevor etwas dastand.
    var isBlank: Bool {
        guard calls.isEmpty, let reply, reply.parts.isEmpty, case .failed(_, false) = reply.state else { return false }
        return true
    }
}

private struct Rollziel {
    let id: UUID
    /// `nil` rollt nur so weit, bis alles zu sehen ist.
    var anchor: UnitPoint? = .top
}

private extension AppSettings.CoachProvider {
    /// Ein Satz, woher die Antwort kommt.
    var answerNote: String {
        switch self {
        case .rules: "Tippe eine Frage an oder schreib deine eigene. Die Antwort entsteht auf deinem iPhone aus deinen Berichten."
        case .onDevice: "Apples Sprachmodell antwortet auf deinem iPhone. Es kann sich irren, prüfe Wichtiges an deinen Werten."
        case .claude: "Claude bekommt eine Übersicht deines Tages und liest nach, was es sonst noch braucht. Claude kann sich irren, prüfe Wichtiges an deinen Werten."
        }
    }
}

/// Große Kugel, Datum und Begrüßung. Ohne `size` keine Kugel.
private struct AssistentKopf: View {
    var size: CGFloat?
    var showsDate = true
    var note: String?
    @Environment(AppModel.self) private var model

    private var greeting: String {
        let name = model.data.profile.name.split(separator: " ").first.map(String.init) ?? ""
        return name.isEmpty ? "Was möchtest du wissen?" : "Hallo \(name)!"
    }

    var body: some View {
        VStack(spacing: Theme.Space.xs) {
            if let size {
                LightOrb(isMoving: true).frame(width: size, height: size).shadow(color: Theme.load.opacity(0.28), radius: size * 0.22, y: size * 0.1).padding(.bottom, Theme.Space.l)
            }
            if showsDate { Text(KoerperText.weekdayDate(model.day)).font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft) }
            Text(greeting).font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            if let note { Text(note).font(.footnote).foregroundStyle(Theme.textFaint).padding(.top, Theme.Space.xs) }
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity)
    }
}

/// Fragen als Karten zum Wischen: vor dem Gespräch alle, danach die passenden, wenn eine Antwort fehlt.
private struct AssistentFragen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var questions: [CoachFrage] = CoachFrage.allCases
    let ask: (CoachFrage) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(questions) { question in
                    Button { ask(question) } label: { card(question) }.buttonStyle(.card)
                }
            }
            .fixedSize(horizontal: false, vertical: true).scrollTargetLayout()
        }
        .contentMargins(.horizontal, Theme.Space.l, for: .scrollContent).scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden)
    }

    private func card(_ question: CoachFrage) -> some View {
        HStack(spacing: Theme.Space.m) {
            Image(systemName: question.symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(question.color)
                .frame(width: 42, height: 42).background(question.color.opacity(0.16), in: .circle).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(question.title(model)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Text(question.hint).font(.footnote).foregroundStyle(Theme.textSoft)
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14).frame(width: typeSize.isAccessibilitySize ? 320 : 264).frame(maxHeight: .infinity)
        .glassCard(padding: 0, radius: 22).accessibilityElement(children: .combine)
    }
}

/// Dieselben Fragen klein über dem Eingabefeld, sobald ein Gespräch läuft.
private struct AssistentVorschlaege: View {
    @Environment(AppModel.self) private var model
    let isDisabled: Bool, ask: (CoachFrage) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: Theme.Space.s) {
                HStack(spacing: Theme.Space.s) {
                    ForEach(CoachFrage.allCases) { question in
                        Button { ask(question) } label: {
                            Label(question.title(model), systemImage: question.symbol).font(.footnote.weight(.semibold)).foregroundStyle(Theme.text).padding(.horizontal, Theme.Space.xs).frame(minHeight: 32)
                        }
                        .buttonStyle(.glass)
                    }
                }
                .padding(.horizontal, Theme.Space.l)
            }
        }
        .scrollIndicators(.hidden).disabled(isDisabled)
    }
}

private struct NachrichtZeile: View {
    @Environment(AppModel.self) private var model
    let message: CoachGespraech.Message
    /// Höhe der Frage oder des Notrufblocks.
    let measured: (CGFloat) -> Void

    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 56)
                Text(message.text.withGluedNumbers).font(.subheadline.weight(.medium)).foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, Theme.Space.l).padding(.vertical, 11)
                    .background(Theme.selected, in: .rect(cornerRadius: 22, style: .continuous))
            }
            .accessibilityElement(children: .combine).accessibilityLabel("Du: \(message.text)")
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured($0) }
        } else if message.reply != nil {
            ClaudeAntwort(message: message, measured: measured)
        } else {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                LightOrb(isMoving: message.state == .running).frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    if !message.calls.isEmpty { Notrufblock(note: message.note, calls: message.calls, measured: measured) }
                    if message.text.isEmpty, message.state == .running {
                        Text("Lichtstand denkt nach").font(.subheadline).foregroundStyle(Theme.textSoft).padding(.top, 4)
                    } else if !message.isEmergency, let change = model.data.changes.first(where: { $0.id == message.change }) {
                        Aktionszeile(record: change).padding(Theme.Space.m).glassCard(padding: 0, radius: 22)
                    } else if !message.text.isEmpty {
                        AntwortText(message.text)
                    }
                    if let reason = message.reason { Text(reason).font(.caption).foregroundStyle(Theme.textSoft) }
                    if message.state == .stopped { Text("Abgebrochen").font(.footnote).foregroundStyle(Theme.textFaint) }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
    }
}

/// Antwort von Claude: Text, gelesene Werte und Einträge in der Reihenfolge, in der sie entstanden. Karten nutzen die ganze Breite.
private struct ClaudeAntwort: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let message: CoachGespraech.Message
    let measured: (CGFloat) -> Void

    var body: some View {
        let parts = message.reply?.parts ?? [], hasHelp = !message.calls.isEmpty
        let first = hasHelp ? nil : parts.firstIndex { if case .change = $0 { false } else { true } }
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            // Bleibt an derselben Stelle stehen, während die Antwort darunter wächst.
            if hasHelp { beside(true) { Notrufblock(note: message.note, calls: message.calls, measured: measured) } }
            ForEach(parts.indices, id: \.self) { index in
                switch parts[index] {
                case .text(let text): beside(index == first) {
                    VStack(alignment: .leading, spacing: 2) {
                        // „Prüf sie kurz“ klänge nach dem Eintragen wie ein offener Schritt. Der Text selbst bleibt, wie er ist.
                        if let note = outdated(index, parts) { Text(note).font(.caption).foregroundStyle(Theme.textSoft) }
                        AntwortText(text, isTorn: isTorn && index == parts.count - 1)
                    }
                }
                case .read(let activity): beside(index == first) { Lesezeile(activity: activity) }
                case .change(let id): if let record = model.data.changes.first(where: { $0.id == id }) { change(record) }
                }
            }
            if hasFooter(parts) { beside(first == nil && !hasHelp) { footer(parts) } }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var isTorn: Bool { if case .failed(_, true) = message.reply?.state { true } else { false } }
    private var isThinking: Bool { message.reply?.state == .thinking }

    /// Die Kugel steht nur vor der ersten Zeile, alles darunter ist eingerückt. In sehr großer Schrift zählt jeder Punkt Breite.
    private func beside(_ showsOrb: Bool, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            if showsOrb { LightOrb(isMoving: message.state == .running).frame(width: 28, height: 28) }
            else if !typeSize.isAccessibilitySize { Color.clear.frame(width: 28, height: 1).accessibilityHidden(true) }
            content().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Davor steht ein Eintrag, der inzwischen zurückgenommen ist, oder ein Vorschlag, über den der Nutzer entschieden hat.
    private func outdated(_ index: Int, _ parts: [ChatReply.Part]) -> String? {
        switch ChatReply.outdated(parts, at: index, changes: model.data.changes) {
        case .undone: "Geschrieben, bevor du das zurückgenommen hast"
        case .undoneByAssistant: "Geschrieben, bevor der Eintrag zurückgenommen wurde"
        case .decided: "Geschrieben, bevor du entschieden hast"
        case nil: nil
        }
    }

    @ViewBuilder private func change(_ record: ChangeRecord) -> some View {
        if record.state == .waiting { PlanVorschlag(record: record) }
        else { Aktionszeile(record: record, showsContent: true).padding(Theme.Space.m).glassCard(padding: 0, radius: 22) }
    }

    private func hasFooter(_ parts: [ChatReply.Part]) -> Bool { isThinking || isTorn || message.state == .stopped }

    private func footer(_ parts: [ChatReply.Part]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            if isThinking { Text("Lichtstand denkt nach").font(.subheadline).foregroundStyle(Theme.textSoft).padding(.top, 4) }
            if isTorn { Text("Unterbrochen").font(.footnote.weight(.medium)).foregroundStyle(Theme.textSoft) }
            if message.state == .stopped { Text("Abgebrochen").font(.footnote).foregroundStyle(Theme.textFaint) }
        }
    }
}

/// „Schlaf der letzten 14 Tage gelesen“. Ein Tipp zeigt genau das, was Claude dabei bekommen hat.
private struct Lesezeile: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let activity: ReadActivity
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { isOpen.toggle() } } label: {
                HStack(spacing: Theme.Space.s) {
                    Image(systemName: activity.isFailed ? "exclamationmark.circle" : "checkmark.circle").foregroundStyle(activity.isFailed ? Theme.attention : Theme.textFaint).accessibilityHidden(true)
                    Text.tidy(activity.title).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true).padding(.vertical, Theme.Space.s)      // sonst stoßen zweizeilige aneinander
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(Theme.textFaint).rotationEffect(.degrees(isOpen ? 180 : 0)).accessibilityHidden(true)
                }
                .font(.footnote)
            }
            .buttonStyle(TextButtonStyle(alignment: .leading)).padding(.vertical, -Theme.Space.s)
            .accessibilityValue(isOpen ? "Aufgeklappt" : "Zugeklappt").accessibilityHint("Zeigt die gelesenen Werte")
            if isOpen {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    ForEach(activity.lines.indices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 1) {
                            if let title = activity.lines[index].title { Text(title).font(.footnote.weight(.semibold)).foregroundStyle(Theme.text) }
                            Text(activity.lines[index].text).font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(Theme.Space.m).glassCard(padding: 0, radius: 18).padding(.top, Theme.Space.s)
            }
        }
    }
}

private struct FehlerKarte: View {
    let failure: CoachFehler, help: (ServerProblem.Remedy) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Label { Text(failure.message).foregroundStyle(Theme.text) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.attention) }
                .fixedSize(horizontal: false, vertical: true)
            if let first = failure.remedies.first { Button(first.title) { help(first) }.buttonStyle(.main) }
            ForEach(failure.remedies.dropFirst(), id: \.self) { remedy in
                Button { help(remedy) } label: { Text(remedy.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).frame(maxWidth: .infinity) }
                    .buttonStyle(TextButtonStyle()).padding(.vertical, -Theme.Space.xs)
            }
        }
        .font(.subheadline).glassCard()
    }
}

extension ServerProblem.Remedy {
    @MainActor var title: String {
        switch self {
        case .retry: "Nochmal versuchen"
        case .newChat: "Neues Gespräch"
        case .withoutClaude: "Antwort ohne Claude"
        case .signIn: ServerZugang.shared.codeTitle
        case .settings: "Assistent einstellen"
        }
    }
}

/// Glasfeld mit rundem Sendeknopf. Während einer Antwort hält derselbe Knopf sie an.
private struct AssistentEingabe: View {
    @Binding var draft: String
    let isTyping: FocusState<Bool>.Binding
    let isAnswering: Bool
    let send: () -> Void, stop: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var canSend: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            TextField(leise: typeSize.isAccessibilitySize ? "Frag etwas" : "Frag Lichtstand etwas", text: $draft, axis: .vertical).lineLimit(1...5).foregroundStyle(Theme.text).focused(isTyping).accessibilityIdentifier("frage")
                .padding(.leading, 20).padding(.vertical, 15).frame(minHeight: 52)
            if isAnswering {
                circle("stop.fill", label: "Antwort abbrechen", isOn: true, action: stop)
            } else {
                circle("arrow.up", label: "Senden", isOn: canSend, action: send).disabled(!canSend)
            }
        }
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
    }

    private func circle(_ symbol: String, label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .bold)).foregroundStyle(isOn ? Theme.onAccent : Theme.textFaint)
                .frame(width: 36, height: 36).background(isOn ? Theme.selected : Theme.cardStrong, in: .circle)
                .frame(width: 52, height: 52).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
}
