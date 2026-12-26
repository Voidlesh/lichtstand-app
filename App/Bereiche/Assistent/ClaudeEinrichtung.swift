import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Zustimmung, Einladungscode, fertig. Erst am Ende antwortet Claude. Wer schon angemeldet ist, etwa nach einer Neuinstallation, stimmt nur zu.
struct ClaudeEinrichtung: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// Nach einer erfolgreichen Anmeldung.
    var done: () -> Void = {}
    @State private var server = ServerZugang.shared
    @State private var isSending = false
    @State private var isFinished = false
    @State private var isTyping = false

    var body: some View {
        NavigationStack {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: Theme.Space.xl) {
                        // Mit Tastatur stünde sonst nur ihr unterer Teil unter dem X.
                        if !isTyping { LightOrb(isMoving: true).frame(width: 84, height: 84).padding(.top, Theme.Space.s).accessibilityHidden(true) }
                        if isFinished { finished } else if !server.hasConsent { consent } else {
                            heading(server.access == .expired ? "Anmeldung abgelaufen" : "Einladungscode", EinladungsCode.note(isExpired: server.access == .expired))
                            EinladungsCode(reader: reader, isSending: $isSending, showsKeyboard: $isTyping, done: finish)
                        }
                    }
                    .padding(Theme.Space.l)
                }
            }
            .scrollDismissesKeyboard(.interactively).scrollBounceBehavior(.basedOnSize).unterLeisteAusblenden().umbruchwache()
            .pageBackground(Theme.sleep, trailing: Theme.load, strength: 0.26)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
        }
        .interactiveDismissDisabled(isSending)
        .task { await server.refreshAccess(); if server.isReady { finish() } }
    }

    private func heading(_ title: String, _ text: String) -> some View {
        VStack(spacing: Theme.Space.s) {
            Text.ganz(title).font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Text.ganz(text).font(.subheadline).foregroundStyle(Theme.textSoft)
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity)
    }

    // MARK: Zustimmung

    @ViewBuilder private var consent: some View {
        heading("Darf Claude mitlesen?", "Claude ist die KI von Anthropic. Damit Claude antworten kann, verlassen diese Angaben dein iPhone.")
        if let older = server.olderConsent {
            Label { Text.ganz("Du hast schon einmal zugestimmt. Neu ist: \(older < 2 ? "was der Assistent sich über dich merkt, dein Wunsch, wie er mit dir reden soll, " : "")Fotos, die du im Gespräch anhängst, Fragen für die Suche im Netz sowie Check-ins und Karten vom Assistenten. Check-ins und Karten beginnen erst, wenn du sie einrichtest oder einschaltest. Deshalb fragen wir noch einmal.").foregroundStyle(Theme.text) }
                icon: { Image(systemName: "info.circle.fill").foregroundStyle(Theme.accent) }
                .labelStyle(ZeichenUeberText()).font(.subheadline).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).glassCard()
        }
        Hinausliste(leaves: SharedWithClaude.allCases.map(\.text), stays: Hinausliste.never + ["„Krank gefühlt“ und „Schmerzen“ aus dem Journal", Hinausliste.ownEntries],
                    note: "Das gilt für die Daten in der App. Was du selbst in eine Frage schreibst oder fotografierst, geht mit hinaus.")
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text.ganz("Alles geht verschlüsselt über unseren Server in Frankfurt an Anthropic in den USA. Unser Server speichert keine Inhalte. Anthropic löscht sie in der Regel nach 30 Tagen, nur bei einem Verstoß gegen die Nutzungsregeln später.")
            Text.ganz("Claude ist eine KI und kann sich irren. Kein Ersatz für ärztlichen Rat.").foregroundStyle(Theme.text)
            Text.ganz("Du kannst die Zustimmung jederzeit in den Einstellungen unter „Assistent“ zurückziehen.")
            Link(destination: URL(string: "https://www.anthropic.com/legal/privacy")!) {
                Text.ganz("Datenschutz bei Anthropic").underline().foregroundStyle(Theme.text).frame(minHeight: 44)
            }
        }
        .font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        VStack(spacing: Theme.Space.m) {
            Button("Zustimmen") { server.setConsent(true); if server.isReady { finish() } }.buttonStyle(.main)
            Button("Nicht jetzt") { dismiss() }.buttonStyle(GleicherKnopf())
        }
    }

    // MARK: Fertig

    private func finish() {
        guard !isFinished else { return }
        model.update(\.settings, recompute: false) { $0.coach = .claude }
        isFinished = true
        done()
    }

    @ViewBuilder private var finished: some View {
        heading("Alles bereit", "Frag, was du wissen willst, lass etwas eintragen oder einen Trainingsplan vorschlagen. Pläne und Mahlzeiten übernimmst immer du.")
        Button("Los geht’s") { dismiss() }.buttonStyle(.main)
    }
}

/// Feld für den Einladungscode mit „Verbinden“. Meldet das iPhone beim Server an, für den Assistenten und für die eigene KI.
struct EinladungsCode: View {
    static func note(isExpired: Bool) -> String {
        isExpired ? "Dein alter Code gilt nicht mehr. Bitte die Person, die dich eingeladen hat, um einen neuen." : "Gib den Code mit 10 Zeichen ein, den du bekommen hast. Er gilt für dieses iPhone."
    }
    /// Der Verlauf, in dem das Feld liegt.
    let reader: ScrollViewProxy
    @Binding var isSending: Bool
    /// Ob gerade getippt wird, für die Seite darum.
    var showsKeyboard = Binding.constant(false)
    let done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var code = ""
    @State private var problem: ServerProblem?
    @FocusState private var isTyping: Bool
    private static let connectID = "verbinden"

    var body: some View {
        VStack(spacing: Theme.Space.m) {
            TextField(leise: "XXXXX-XXXXX", text: $code)
                .font(.system(.title2, design: .monospaced).weight(.semibold)).foregroundStyle(Theme.text).multilineTextAlignment(.center)
                .textInputAutocapitalization(.characters).autocorrectionDisabled().keyboardType(.asciiCapable).textContentType(.oneTimeCode)
                .submitLabel(.go).onSubmit(send).focused($isTyping).onChange(of: isTyping) { showsKeyboard.wrappedValue = isTyping }.accessibilityLabel("Einladungscode")
                .onChange(of: code) { let tidy = InviteCode.tidied(code); if tidy != code { code = tidy }; problem = nil }
                .frame(minHeight: 56).glassCard(padding: Theme.Space.s).tippKasten($isTyping)
            // Mit dem neuen Code ist die alte Kopie von hier nicht mehr zu erreichen. Das gehört vor den Knopf.
            if ServerZugang.shared.access == .expired, let engine = Abgleich.shared.engine, engine.hasSomething {
                Text.ganz(SyncText.expired(engine.state, now: Date())).font(.subheadline).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            if let problem {
                Label { Text.ganz(problem.text()).foregroundStyle(Theme.text) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.attention) }
                    .labelStyle(ZeichenUeberText()).font(.subheadline).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            } else if InviteCode.hasForeign(code) {
                Text.ganz("Im Code kommen nur Buchstaben und Ziffern vor, aber kein I, L, O, 0 und 1.").font(.subheadline).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        // Auf einem kleinen iPhone lägen Meldung und Knopf sonst hinter der Tastatur.
        .task(id: "\(isTyping) \(problem?.text() ?? "")") {
            guard isTyping || problem != nil else { return }
            try? await Task.sleep(for: .milliseconds(400))      // bis die Tastatur steht
            if !Task.isCancelled { withAnimation(reduceMotion ? nil : .default) { reader.scrollTo(Self.connectID) } }
        }
        Button(action: send) { if isSending { ProgressView().tint(Theme.onAccent).accessibilityLabel("Wird geprüft") } else { Text.ganz("Verbinden") } }
            .buttonStyle(.main).disabled(isSending || InviteCode(code) == nil)
            // Beim Rollen bleibt so etwas Luft zur Tastatur.
            .padding(.bottom, Theme.Space.m).id(Self.connectID)
            .onAppear { isTyping = true }
    }

    private func send() {
        guard !isSending, let invite = InviteCode(code) else { return }
        isSending = true; problem = nil
        Task {
            defer { isSending = false }
            do { try await ServerZugang.shared.signUp(invite); isTyping = false; done() } catch { problem = error as? ServerProblem ?? ServerProblem(.unavailable) }
        }
    }
}

/// So groß wie der Hauptknopf daneben, nur ohne Farbe.
struct GleicherKnopf: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).foregroundStyle(isEnabled ? Theme.text : Theme.textSoft).multilineTextAlignment(.center)
            .padding(.horizontal, Theme.Space.l).padding(.vertical, Theme.Space.s)
            .frame(maxWidth: .infinity, minHeight: 50).background(Theme.cardStrong, in: MainButtonStyle.shape).contentShape(MainButtonStyle.shape).opacity(configuration.isPressed ? 0.75 : 1)
    }
}
