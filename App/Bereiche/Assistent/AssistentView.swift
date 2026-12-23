import Accessibility
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Gespräch mit dem Assistenten.
struct AssistentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(ClaudeCoach.consentKey) private var hasConsent = false
    @State private var talk = CoachGespraech.shared
    @State private var hasKey = false
    @State private var showsSettings = false

    init() {}

    /// Was vor der ersten Frage noch fehlt.
    private enum Obstacle { case ready, unavailable(String), key, consent }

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

    var body: some View {
        NavigationStack {
            content
                .pageBackground(Theme.recovery)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { barItems }
                .navigationDestination(isPresented: $showsSettings) { CoachEinstellungenView() }
        }
        .onAppear(perform: refreshState)
        .onChange(of: showsSettings) { refreshState() }
    }

    private func refreshState() {
        hasKey = SchluesselTresor.read() != nil
        talk.prepare(for: model)
    }

    @ToolbarContentBuilder private var barItems: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("Neues Gespräch", systemImage: "square.and.pencil") { talk.reset() }.disabled(talk.messages.isEmpty)
            Button("Coach einstellen", systemImage: "slider.horizontal.3") { showsSettings = true }
        }
    }

    @ViewBuilder private var content: some View {
        switch obstacle {
        case .ready: conversation
        case .unavailable(let reason):
            blocked(EmptyNote(symbol: "iphone.slash", title: "Modell nicht verfügbar", text: reason, actionTitle: "Anderen Anbieter wählen") { showsSettings = true })
        case .key:
            blocked(EmptyNote(symbol: "key", title: "Claude-Schlüssel fehlt", text: "Für Antworten von Claude brauchst du einen eigenen Schlüssel von Anthropic.", actionTitle: "Schlüssel eintragen") { showsSettings = true })
        case .consent:
            blocked(ClaudeZustimmung(model: .find(model.data.settings.claudeModel), accept: { hasConsent = true }, decline: { showsSettings = true }))
        }
    }

    private func blocked(_ view: some View) -> some View {
        ScrollView { VStack(alignment: .leading, spacing: Theme.Space.l) { AssistentKopf(provider: provider); view }.padding(Theme.Space.l) }
    }

    @ViewBuilder private var start: some View {
        AssistentKopf(provider: provider)
        AssistentFragen { talk.ask($0, model: model) }
        if model.needsHealthAccess {
            HealthZugriffHinweis(text: "Ohne Apple Health kennt Lichtstand deine Messwerte nicht und kann das meiste nur allgemein beantworten.")
        }
    }

    private var conversation: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    if talk.messages.isEmpty { start }
                    ForEach(talk.messages) { message in NachrichtZeile(message: message) }
                    if let failure = talk.failure {
                        FehlerKarte(failure: failure, retry: { talk.retry(model) }, settings: { showsSettings = true })
                    }
                    Color.clear.frame(height: 1).id("ende").accessibilityHidden(true)
                }
                .padding(Theme.Space.l)
            }
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            .onChange(of: talk.messages.count) {
                withAnimation(reduceMotion ? nil : .default) { reader.scrollTo("ende", anchor: .bottom) }
            }
            .id(talk.messages.isEmpty)      // Startseite und Gespräch beginnen jeweils oben
        }
        .safeAreaInset(edge: .bottom) { AssistentEingabe(talk: talk) }
        .onChange(of: talk.isAnswering) { _, answering in
            if !answering, let last = talk.messages.last, last.role == .coach { AccessibilityNotification.Announcement(last.text).post() }
        }
    }
}

/// Alle Fragen untereinander, solange noch kein Gespräch läuft.
private struct AssistentFragen: View {
    @Environment(AppModel.self) private var model
    let ask: (CoachFrage) -> Void

    var body: some View {
        GlassEffectContainer(spacing: Theme.Space.s) {
            VStack(spacing: Theme.Space.s) {
                ForEach(CoachFrage.allCases) { question in row(question) }
            }
        }
    }

    private func row(_ question: CoachFrage) -> some View {
        Button { ask(question) } label: {
            HStack(spacing: Theme.Space.m) {
                Image(systemName: question.symbol).foregroundStyle(Theme.recovery).frame(width: 28).accessibilityHidden(true)
                Text(question.title(model)).foregroundStyle(Theme.text).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 28)
            .glassCard(padding: Theme.Space.m)
        }
        .buttonStyle(.plain)
    }
}

private struct AssistentKopf: View {
    let provider: AppSettings.CoachProvider

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            LightOrb().frame(width: 56, height: 56)
            Text("Was möchtest du wissen?").font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Text(note).font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var note: String {
        switch provider {
        case .rules: "Tippe eine Frage an. Die Antwort entsteht auf deinem iPhone aus deinen Berichten."
        case .onDevice: "Apples Sprachmodell antwortet direkt auf deinem iPhone. Es kann sich irren, prüfe wichtige Aussagen an deinen Werten."
        case .claude: "Claude antwortet über das Internet und bekommt dafür deine Werte. Es kann sich irren, prüfe wichtige Aussagen an deinen Werten."
        }
    }
}

private struct NachrichtZeile: View {
    let message: CoachGespraech.Message

    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 48)
                Text(message.text).foregroundStyle(Theme.text)
                    .padding(.horizontal, Theme.Space.l).padding(.vertical, Theme.Space.m)
                    .background(Theme.cardStrong, in: .rect(cornerRadius: Theme.Radius.card))
            }
            .accessibilityElement(children: .combine).accessibilityLabel("Du: \(message.text)")
        } else {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                LightOrb().frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    if message.text.isEmpty { ProgressView().accessibilityLabel("Antwort entsteht") } else {
                        Text(formatted).foregroundStyle(Theme.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                    if message.state == .stopped { Text("Abgebrochen").font(.footnote).foregroundStyle(Theme.textFaint) }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var formatted: AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: message.text, options: options)) ?? AttributedString(message.text)
    }
}

private struct FehlerKarte: View {
    let failure: CoachFehler, retry: () -> Void, settings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Label(failure.message, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            switch failure.remedy {
            case .retry: Button("Erneut versuchen", action: retry).buttonStyle(.glass)
            case .settings: Button("Coach einstellen", action: settings).buttonStyle(.glass)
            case .none: EmptyView()
            }
        }
        .font(.subheadline).glassCard()
    }
}

/// Vorschläge und, bei Sprachmodellen, ein Textfeld.
private struct AssistentEingabe: View {
    let talk: CoachGespraech
    @Environment(AppModel.self) private var model
    @State private var draft = ""

    private var hasTextField: Bool { model.data.settings.coach != .rules }
    private var hasStarted: Bool { !talk.messages.isEmpty }
    private var canSend: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        if hasStarted || hasTextField {
            VStack(spacing: Theme.Space.m) {
                if hasStarted { suggestions }
                if hasTextField { field }
            }
            .padding(.vertical, Theme.Space.m)
        }
    }

    private var suggestions: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: Theme.Space.s) {
                HStack(spacing: Theme.Space.s) {
                    ForEach(CoachFrage.allCases) { question in
                        Button { talk.ask(question, model: model) } label: {
                            Text(question.title(model)).font(.subheadline).foregroundStyle(Theme.text).padding(.horizontal, Theme.Space.s).frame(minHeight: 32)
                        }
                        .buttonStyle(.glass)
                    }
                }
                .padding(.horizontal, Theme.Space.l)
            }
        }
        .scrollIndicators(.hidden).disabled(talk.isAnswering)
    }

    private var field: some View {
        HStack(alignment: .bottom, spacing: Theme.Space.s) {
            TextField("Frag Lichtstand etwas", text: $draft, axis: .vertical).lineLimit(1...5).foregroundStyle(Theme.text)
                .padding(.horizontal, Theme.Space.l).padding(.vertical, Theme.Space.m).frame(minHeight: 48)
                .glassEffect(.regular, in: .rect(cornerRadius: 24))
            if talk.isAnswering {
                Button { talk.stop() } label: { Image(systemName: "stop.fill").frame(width: 32, height: 32) }
                    .buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel("Antwort abbrechen")
            } else {
                Button(action: send) { Image(systemName: "arrow.up").fontWeight(.semibold).foregroundStyle(canSend ? Theme.onAccent : Theme.textSoft).frame(width: 32, height: 32) }
                    .buttonStyle(.glassProminent).buttonBorderShape(.circle).disabled(!canSend).accessibilityLabel("Senden")
            }
        }
        .padding(.horizontal, Theme.Space.l)
    }

    private func send() {
        let question = draft
        draft = ""
        talk.ask(question, model: model)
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
        "Einblicke aus deinem Tagebuch, zum Beispiel zu Alkohol",
        "deine Fragen und das laufende Gespräch"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Text("Gesundheitswerte an Anthropic senden?").font(.sectionTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Text("Damit Claude antworten kann, schickt Lichtstand bei jeder Frage diese Daten verschlüsselt an Anthropic (USA):").foregroundStyle(Theme.textSoft)
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                ForEach(Self.items, id: \.self) { item in
                    Label { Text(item) } icon: { Image(systemName: "arrow.up.right").foregroundStyle(Theme.recovery) }
                }
            }
            .foregroundStyle(Theme.text)
            Text("Name und Geburtsdatum werden nicht gesendet. Anthropic kann Anfragen speichern, bei Opus 5.6 sind 30 Tage vorgeschrieben. Die Kosten rechnet Anthropic über deinen Schlüssel ab, eingestellt ist \(model.name). Du kannst die Zustimmung jederzeit in den Einstellungen zurücknehmen.")
                .foregroundStyle(Theme.textSoft)
            Link("Datenschutz bei Anthropic", destination: URL(string: "https://www.anthropic.com/legal/privacy")!)
            Button(action: accept) { Text("Zustimmen").foregroundStyle(Theme.onAccent).frame(maxWidth: .infinity, minHeight: 32) }.buttonStyle(.glassProminent)
            Button(action: decline) { Text("Anderen Anbieter wählen").frame(maxWidth: .infinity, minHeight: 32) }.buttonStyle(.glass)
        }
        .font(.subheadline).fixedSize(horizontal: false, vertical: true).glassCard(padding: Theme.Space.xl)
    }
}
