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
    @AppStorage(ClaudeCoach.consentKey) private var hasConsent = false
    @State private var talk = CoachGespraech.shared
    @State private var hasKey = false
    @State private var showsSettings = false
    @State private var draft = ""
    /// Mitgebrachte Frage. Sie steht im Eingabefeld, bis sie gestellt werden kann. Darf sie das iPhone nicht verlassen, wartet sie
    /// unsichtbar: Aus dem Feld heraus gälte sie als selbst geschrieben.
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
    /// Das Gespräch steht ganz oben.
    @State private var isAtTop = true

    init() {}

    /// Was vor der ersten Frage noch fehlt.
    private enum Obstacle: Equatable { case ready, unavailable(String), key, consent }

    private var provider: AppSettings.CoachProvider { model.data.settings.coach }
    private var obstacle: Obstacle {
        switch provider {
        case .rules: return .ready
        case .onDevice:
            if let reason = GeraeteCoach.unavailableReason { return .unavailable(reason) }
            return .ready
        case .claude:
            if !hasKey { return .key }
            return hasConsent ? .ready : .consent
        }
    }
    private var canAsk: Bool { obstacle == .ready }

    var body: some View {
        #if DEBUG
        let _ = RollZaehler.shared.drewConversation()
        #endif
        NavigationStack {
            content
                .safeAreaInset(edge: .bottom, spacing: 0) { input }
                #if DEBUG
                .overlay(alignment: .topLeading) { RollZaehlerAnzeige() }
                #endif
                .pageBackground(Theme.sleep, trailing: Theme.load, strength: 0.26)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { barItems }
                .navigationDestination(isPresented: $showsSettings) { CoachEinstellungenView() }
        }
        .onAppear { refreshState(); takeQuestion() }
        .onChange(of: router.question) { takeQuestion() }
        .onChange(of: showsSettings) { refreshState(); askPending() }
        .onChange(of: canAsk) { askPending() }
        .onChange(of: talk.isAnswering) { _, answering in
            guard !answering else { return }
            if let last = talk.messages.last, last.role == .coach { AccessibilityNotification.Announcement([last.note, last.text].compactMap { $0 }.joined(separator: " ")).post() }
            askPending()
        }
        .onChange(of: talk.failureNote) {
            if let note = talk.failureNote { AccessibilityNotification.Announcement(note).post() }
        }
        .onChange(of: talk.messages.count) {
            // Antworten ohne Sprachmodell und Vorrangfälle sind sofort da, `isAnswering` ändert sich dabei nicht.
            guard let last = talk.messages.last, last.role == .coach, last.state == .done, provider == .rules || last.isOwn else { return }
            AccessibilityNotification.Announcement([last.note, last.text].compactMap { $0 }.joined(separator: " ")).post()
        }
    }

    private func refreshState() {
        hasKey = SchluesselTresor.read() != nil
        talk.prepare(for: model)
    }

    // MARK: Mitgebrachte Frage

    private func takeQuestion() {
        guard let question = router.question else { return }
        router.question = nil
        pending = question
        if question.outgoing != nil { draft = question.text }
        askPending(question)
    }

    /// Stellt die mitgebrachte Frage, sobald das Gespräch bereit ist. Wer sie inzwischen geändert hat, schickt sie selbst ab.
    /// Solange die Einstellungen offen sind, wartet sie: Danach beginnt bei neuem Anbieter ein neues Gespräch.
    private func askPending(_ fresh: CoachQuestion? = nil) {
        guard let question = fresh ?? pending, !talk.isAnswering, !showsSettings else { return }
        let isInField = question.outgoing != nil
        guard fresh != nil || !isInField || draft == question.text else { pending = nil; return }
        guard canAsk else { return }
        talk.ask(question, model: model)
        pending = nil
        if isInField { draft = "" }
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
        switch obstacle {
        case .ready: if talk.messages.isEmpty { start } else { conversation }
        case .unavailable(let reason):
            blocked(EmptyNote(symbol: "iphone.slash", title: "Modell nicht verfügbar", text: reason, actionTitle: "Anderen Anbieter wählen") { showsSettings = true })
        case .key:
            blocked(EmptyNote(symbol: "key", title: "Claude-Schlüssel fehlt", text: "Für Antworten von Claude brauchst du einen eigenen Schlüssel von Anthropic.", actionTitle: "Schlüssel eintragen") { showsSettings = true })
        case .consent:
            blocked(ClaudeZustimmung(model: .find(model.data.settings.claudeModel), accept: { hasConsent = true }, decline: { showsSettings = true }))
        }
    }

    private func blocked(_ view: some View) -> some View {
        ScrollView { VStack(spacing: Theme.Space.xl) { AssistentKopf(size: 92); view }.padding(Theme.Space.l) }.scrollDismissesKeyboard(.interactively)
    }

    /// Kugel und Begrüßung in der Mitte, die Fragekarten direkt über dem Eingabefeld.
    private var start: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: Theme.Space.xl) {
                    Spacer(minLength: 0)
                    AssistentKopf(size: 136, note: provider.answerNote).padding(.horizontal, Theme.Space.xl)
                    Spacer(minLength: 0)
                    AssistentFragen { talk.ask($0, model: model) }
                    if model.needsHealthAccess {
                        HealthZugriffHinweis(text: "Ohne Apple Health kennt Lichtstand deine Messwerte nicht und kann das meiste nur allgemein beantworten.").padding(.horizontal, Theme.Space.l)
                    }
                }
                .padding(.vertical, Theme.Space.m).frame(minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively)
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
                            NachrichtZeile(message: message) { if let new = changed($0, heights[message.id]) { heights[message.id] = new } }
                            if isLast, !message.isEmergency, !message.suggestions.isEmpty {
                                AssistentFragen(questions: message.suggestions) { talk.ask($0, model: model) }.padding(.horizontal, -Theme.Space.l)
                            }
                        }
                        // Die letzte Antwort füllt den Rest der Höhe, sonst kann ihre Frage nicht nach oben rollen.
                        .frame(minHeight: isLast && message.role == .coach ? restHeight : nil, alignment: .top)
                    }
                    if let failure = talk.failure {
                        VStack(alignment: .leading, spacing: Theme.Space.l) {
                            if let note = talk.failureNote { Notrufblock(note: note, calls: HelpLine.allCases) }
                            FehlerKarte(failure: failure, retry: { talk.retry(model) }, settings: { showsSettings = true })
                        }
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if let new = changed($0, failureHeight) { failureHeight = new } }
                        .id(Self.failureID)
                    }
                }
                .padding(Theme.Space.l)
            }
            .scrollDismissesKeyboard(.interactively)
            // Höhe ohne Kopfleiste, Eingabe und Tastatur.
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if let new = changed($0, visibleHeight) { visibleHeight = new } }
            .onAppear { isAtTop = true }
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top < 1 } action: { isAtTop = $1 }
            .onScrollPhaseChange { _, phase in
                #if DEBUG
                RollZaehler.shared.moved(to: phase)
                #endif
                if phase == .interacting { scrolling.settle(turn) }
            }
            // Solange sich Höhe oder Messwerte ändern, etwa weil die Tastatur noch geht, wird neu entschieden.
            .task(id: layout) {
                #if DEBUG
                RollZaehler.shared.moved(turn: turn, layout: layout)
                #endif
                guard scrolling.isOpen(turn) else { return }
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled, let target = scrollTarget, scrolling.roll(turn) else { return }
                let move = target.place.move(isFirstQuestion: lastQuestion?.id == talk.messages.first?.id, isAtTop: isAtTop)
                #if DEBUG
                if move != .stay { RollZaehler.shared.roll("\(move) \(target.place)") }
                #endif
                switch move {
                case .stay: break
                case .jump: reader.scrollTo(target.id, anchor: .top)
                case .glide: withAnimation(reduceMotion ? nil : .default) { reader.scrollTo(target.id, anchor: .top) }
                }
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

    /// Neue Höhe, oder `nil`, wenn sie praktisch gleich ist. Jedes Schreiben zeichnete das Gespräch neu.
    private func changed(_ measured: CGFloat, _ old: CGFloat?) -> CGFloat? {
        let new = CGFloat(ChatScroll.height(Double(measured), after: Double(old ?? 0)))
        return new == old ? nil : new
    }

    private var restHeight: CGFloat {
        max(0, visibleHeight - (lastQuestion.flatMap { heights[$0.id] } ?? 0) - Theme.Space.xl - 2 * Theme.Space.l)
    }

    /// Die Frage. Passt die Hilfe darunter nicht mehr ganz hin, die Hilfe.
    private var scrollTarget: (place: ChatScroll, id: UUID)? {
        guard let question = lastQuestion else { return nil }
        let reply = talk.messages.last.flatMap { $0.role == .coach && !$0.calls.isEmpty ? $0 : nil }
        let failed = talk.failureNote != nil
        let help = failed ? failureHeight : reply.flatMap { heights[$0.id] }
        let place = ChatScroll.target(visible: Double(visibleHeight), question: Double(heights[question.id] ?? 0), help: help.map(Double.init), gaps: Double(Theme.Space.xl + Theme.Space.l))
        let id = place == .question ? question.id : failed ? Self.failureID : reply?.id
        return id.map { (place, $0) }
    }

    private var input: some View {
        VStack(spacing: Theme.Space.m) {
            if showsStrip {
                AssistentVorschlaege(isDisabled: talk.isAnswering) { talk.ask($0, model: model) }
                    .accessibilityElement(children: .contain).accessibilityIdentifier("vorschlaege")
            }
            AssistentEingabe(draft: $draft, isTyping: $isTyping, isAnswering: talk.isAnswering, canAsk: canAsk, send: { send() }, stop: { talk.stop() }).padding(.horizontal, Theme.Space.l)
            if provider == .rules, !hidesExtras { modelLine }
        }
        .padding(.top, Theme.Space.m).padding(.bottom, provider == .rules && !hidesExtras ? 0 : Theme.Space.m)
        .accessibilityElement(children: .contain).accessibilityIdentifier("eingabe")
        // Ohne eigenen Grund läge die Schrift auf der Antwort dahinter.
        .background {
            LinearGradient(stops: [.init(color: Theme.page.opacity(0), location: 0), .init(color: Theme.page, location: 0.2)], startPoint: .top, endPoint: .bottom)
                .padding(.top, -Theme.Space.xl).ignoresSafeArea()
        }
    }

    /// Vorschläge und Zeile zum Sprachmodell weichen im Notfall immer, sonst bei sehr großer Schrift, wenn die Hilfe den Platz braucht.
    private var hidesExtras: Bool {
        guard let last = talk.messages.last else { return false }
        return last.isEmergency || typeSize.isAccessibilitySize && !last.calls.isEmpty
    }

    /// Unter einer Antwort mit eigenen Fragekarten wäre die Leiste doppelt.
    private var showsStrip: Bool { canAsk && !hidesExtras && talk.messages.last.map { $0.suggestions.isEmpty } ?? false }

    private var modelLine: some View {
        Button { showsSettings = true } label: {
            Text("Ausführlicher antwortet ein Sprachmodell").font(.footnote).foregroundStyle(Theme.textSoft).multilineTextAlignment(.center)
        }
        .buttonStyle(TextButtonStyle()).padding(.top, -Theme.Space.s).padding(.horizontal, Theme.Space.l).accessibilityHint("Öffnet die Auswahl")
    }

    private func send() {
        let question = CoachQuestion(typed: draft.trimmingCharacters(in: .whitespacesAndNewlines))
        draft = ""; pending = nil
        // Die Tastatur gäbe sonst zu wenig Höhe für Frage und Hilfe.
        isTyping = false
        talk.ask(question, model: model)
    }
}

private extension AppSettings.CoachProvider {
    /// Ein Satz, woher die Antwort kommt.
    var answerNote: String {
        switch self {
        case .rules: "Tippe eine Frage an oder schreib deine eigene. Die Antwort entsteht auf deinem iPhone aus deinen Berichten."
        case .onDevice: "Apples Sprachmodell antwortet auf deinem iPhone. Es kann sich irren, prüfe Wichtiges an deinen Werten."
        case .claude: "Claude bekommt für die Antwort deine Werte über das Internet. Es kann sich irren, prüfe Wichtiges an deinen Werten."
        }
    }
}

/// Große Kugel, Datum und Begrüßung.
private struct AssistentKopf: View {
    let size: CGFloat
    var note: String?
    @Environment(AppModel.self) private var model

    private var greeting: String {
        let name = model.data.profile.name.split(separator: " ").first.map(String.init) ?? ""
        return name.isEmpty ? "Was möchtest du wissen?" : "Hallo \(name)!"
    }

    var body: some View {
        VStack(spacing: Theme.Space.xs) {
            LightOrb(isMoving: true).frame(width: size, height: size).shadow(color: Theme.load.opacity(0.28), radius: size * 0.22, y: size * 0.1).padding(.bottom, Theme.Space.l)
            Text(KoerperText.weekdayDate(.today)).font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft)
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
                Text(message.text).font(.subheadline.weight(.medium)).foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, Theme.Space.l).padding(.vertical, 11)
                    .background(Theme.selected, in: .rect(cornerRadius: 22, style: .continuous))
            }
            .accessibilityElement(children: .combine).accessibilityLabel("Du: \(message.text)")
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured($0) }
        } else {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                LightOrb(isMoving: message.state == .running).frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    if !message.calls.isEmpty {
                        Notrufblock(note: message.note, calls: message.calls).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured($0) }
                    }
                    if message.text.isEmpty, message.state == .running {
                        Text("Lichtstand denkt nach").font(.subheadline).foregroundStyle(Theme.textSoft).padding(.top, 4)
                    } else if !message.isEmergency, let change = model.data.changes.first(where: { $0.id == message.change }) {
                        Aktionszeile(record: change).padding(Theme.Space.m).glassCard(padding: 0, radius: 22)
                    } else if !message.text.isEmpty {
                        Text(formatted).font(.subheadline).lineSpacing(4).foregroundStyle(Theme.text).textSelection(.enabled).padding(.top, 4)
                    }
                    if message.state == .stopped { Text("Abgebrochen").font(.footnote).foregroundStyle(Theme.textFaint) }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
    }

    private var formatted: AttributedString {
        // Zahl und Prozentzeichen bleiben in einer Zeile.
        let text = message.text.replacingOccurrences(of: " %", with: "\u{a0}%").replacingOccurrences(of: " Min.", with: "\u{a0}Min.")
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

/// Hinweis und Nummern zum Antippen, immer vor der Antwort.
private struct Notrufblock: View {
    let note: String?, calls: [HelpLine]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if let note { Text(note).font(.footnote).foregroundStyle(Theme.textSoft) }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Space.s) { buttons }
                // Untereinander darf die Schrift eher kleiner werden als abgeschnitten.
                VStack(alignment: .leading, spacing: Theme.Space.s) { buttons }.minimumScaleFactor(0.6)
            }
        }
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var buttons: some View {
        ForEach(calls, id: \.self) { line in
            Link(destination: line.url) {
                Label(line.title, systemImage: "phone.fill").font(.footnote.weight(.semibold)).foregroundStyle(Theme.text)
                    .lineLimit(1).padding(.horizontal, Theme.Space.m).frame(minHeight: 44).background(Theme.cardStrong, in: .capsule)
            }
            .accessibilityLabel(line.spoken)
        }
    }
}

private struct FehlerKarte: View {
    let failure: CoachFehler, retry: () -> Void, settings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Label { Text(failure.message).foregroundStyle(Theme.text) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.attention) }
                .fixedSize(horizontal: false, vertical: true)
            switch failure.remedy {
            case .retry: Button("Erneut versuchen", action: retry).buttonStyle(.main)
            case .settings: Button("Assistent einstellen", action: settings).buttonStyle(.main)
            case .none: EmptyView()
            }
        }
        .font(.subheadline).glassCard()
    }
}

/// Glasfeld mit rundem Sendeknopf. Während einer Antwort hält derselbe Knopf sie an.
private struct AssistentEingabe: View {
    @Binding var draft: String
    let isTyping: FocusState<Bool>.Binding
    let isAnswering: Bool, canAsk: Bool
    let send: () -> Void, stop: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var canSend: Bool { canAsk && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            TextField(leise: typeSize.isAccessibilitySize ? "Frag etwas" : "Frag Lichtstand etwas", text: $draft, axis: .vertical).lineLimit(1...5).foregroundStyle(Theme.text).focused(isTyping)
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

/// Aufklärung vor der ersten Übertragung an Anthropic.
struct ClaudeZustimmung: View {
    let model: ClaudeModell, accept: () -> Void, decline: () -> Void

    private static let items = [
        "Alter in Jahren und Geschlecht, falls eingetragen",
        "Schlaf, Erholung, Belastung, Stress und Energie von heute samt ihren Bestandteilen",
        "Vitalwerte, Ernährung, Wasser und Koffein von heute",
        "Tageswerte der letzten 14 Tage",
        "Trainingsstand, Trainingsplan dieser Woche und biologisches Alter",
        "Einblicke aus deinem Journal, zum Beispiel zu Alkohol",
        "deine Fragen und das laufende Gespräch"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Text("Gesundheitswerte an Anthropic senden?").font(.sectionTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Text("Damit Claude antworten kann, schickt Lichtstand bei jeder Frage diese Daten verschlüsselt an Anthropic (USA):").foregroundStyle(Theme.textSoft)
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                ForEach(Self.items, id: \.self) { item in
                    Label { Text(item) } icon: { Image(systemName: "arrow.up.right").foregroundStyle(Theme.accent) }
                }
            }
            .foregroundStyle(Theme.text)
            Text("Name und Geburtsdatum werden nicht gesendet. Anthropic kann Anfragen speichern, bei Opus 5.6 sind 30 Tage vorgeschrieben. Die Kosten rechnet Anthropic über deinen Schlüssel ab, eingestellt ist \(model.name). Du kannst die Zustimmung jederzeit in den Einstellungen zurücknehmen.")
                .foregroundStyle(Theme.textSoft)
            Link("Datenschutz bei Anthropic", destination: URL(string: "https://www.anthropic.com/legal/privacy")!).tint(Theme.accent)
            Button("Zustimmen", action: accept).buttonStyle(.main)
            Button(action: decline) { Text("Anderen Anbieter wählen").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).frame(maxWidth: .infinity) }.buttonStyle(TextButtonStyle())
        }
        .font(.subheadline).fixedSize(horizontal: false, vertical: true).glassCard(padding: Theme.Space.xl)
    }
}
