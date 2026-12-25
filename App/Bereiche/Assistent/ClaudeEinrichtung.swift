import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Zustimmung, Einladungscode, fertig. Erst am Ende antwortet Claude. Wer schon angemeldet ist, etwa nach einer Neuinstallation, stimmt nur zu.
struct ClaudeEinrichtung: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Nach einer erfolgreichen Anmeldung.
    var done: () -> Void = {}
    @State private var server = ServerZugang.shared
    @State private var code = ""
    @State private var isSending = false
    @State private var problem: ServerProblem?
    @State private var isFinished = false
    @FocusState private var isTyping: Bool
    private static let connectID = "verbinden"

    var body: some View {
        NavigationStack {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: Theme.Space.xl) {
                        // Mit Tastatur stünde sonst nur ihr unterer Teil unter dem X.
                        if !isTyping { LightOrb(isMoving: true).frame(width: 84, height: 84).padding(.top, Theme.Space.s).accessibilityHidden(true) }
                        if isFinished { finished } else if !server.hasConsent { consent } else { invitation }
                    }
                    .padding(Theme.Space.l)
                }
                // Auf einem kleinen iPhone lägen Meldung und Knopf sonst hinter der Tastatur.
                .task(id: "\(isTyping) \(problem?.text() ?? "")") {
                    guard isTyping || problem != nil else { return }
                    try? await Task.sleep(for: .milliseconds(400))      // bis die Tastatur steht
                    if !Task.isCancelled { withAnimation(reduceMotion ? nil : .default) { reader.scrollTo(Self.connectID) } }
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
            Text(title).font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Text.tidy(text).font(.subheadline).foregroundStyle(Theme.textSoft)
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity)
    }

    // MARK: Zustimmung

    private static let kept = [
        "Name und Geburtsdatum", "Laborwerte und Zyklus", "Blutzucker und Blutdruck", "deine gestellten Weckzeiten", "„Krank gefühlt“ und „Schmerzen“ aus dem Journal", "eigene Journal-Einträge, die du nicht einzeln freigibst",
    ]

    @ViewBuilder private var consent: some View {
        heading("Darf Claude mitlesen?", "Claude ist die KI von Anthropic. Damit Claude antworten kann, verlassen diese Angaben dein iPhone.")
        if let older = server.olderConsent {
            Label { Text("Du hast schon einmal zugestimmt. Neu ist: \(older < 2 ? "Was der Assistent sich über dich merkt, dein Wunsch, wie er mit dir reden soll, und Fotos" : "Fotos"), die du im Gespräch anhängst, gehen jetzt mit. Deshalb fragen wir noch einmal.").foregroundStyle(Theme.text) }
                icon: { Image(systemName: "info.circle.fill").foregroundStyle(Theme.accent) }
                .font(.subheadline).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).glassCard()
        }
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            list("Das geht hinaus", SharedWithClaude.allCases.map(\.text), "arrow.up.right", Theme.accent)
            Divider().overlay(Theme.line)
            list("Das geht nie hinaus", Self.kept, "lock.fill", Theme.textSoft)
            Text("Außer du schreibst es selbst in eine Frage oder es ist auf einem Foto.").font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .glassCard(padding: Theme.Space.xl)
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text("Alles geht verschlüsselt über unseren Server in Frankfurt an Anthropic in den USA. Unser Server speichert keine Inhalte. Anthropic löscht sie in der Regel nach 30 Tagen, nur bei einem Verstoß gegen die Nutzungsregeln später.")
            Text("Claude ist eine KI und kann sich irren. Kein Ersatz für ärztlichen Rat.").foregroundStyle(Theme.text)
            Text("Du kannst die Zustimmung jederzeit in den Einstellungen unter „Assistent“ zurückziehen.")
            Link(destination: URL(string: "https://www.anthropic.com/legal/privacy")!) {
                Text("Datenschutz bei Anthropic").underline().foregroundStyle(Theme.text).frame(minHeight: 44)
            }
        }
        .font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        VStack(spacing: Theme.Space.m) {
            Button("Zustimmen") { server.setConsent(true); if server.isReady { finish() } }.buttonStyle(.main)
            Button("Nicht jetzt") { dismiss() }.buttonStyle(GleicherKnopf())
        }
    }

    private func list(_ title: String, _ items: [String], _ symbol: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(title).font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            ForEach(items, id: \.self) { item in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
                    Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(color).frame(width: 18).accessibilityHidden(true)
                    // Breite direkt am Text: Sonst misst er in voller Breite, wird in einer knapperen gezeichnet und verliert die letzte Zeile.
                    Text(item).font(.subheadline).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Code

    @ViewBuilder private var invitation: some View {
        heading(server.access == .expired ? "Anmeldung abgelaufen" : "Einladungscode", "Gib den Code mit 10 Zeichen ein, den du bekommen hast. Er gilt für dieses iPhone.")
        VStack(spacing: Theme.Space.m) {
            TextField(leise: "XXXXX-XXXXX", text: $code)
                .font(.system(.title2, design: .monospaced).weight(.semibold)).foregroundStyle(Theme.text).multilineTextAlignment(.center)
                .textInputAutocapitalization(.characters).autocorrectionDisabled().keyboardType(.asciiCapable).textContentType(.oneTimeCode)
                .submitLabel(.go).onSubmit(send).focused($isTyping).accessibilityLabel("Einladungscode")
                .onChange(of: code) { let tidy = InviteCode.tidied(code); if tidy != code { code = tidy }; problem = nil }
                .frame(minHeight: 56).glassCard(padding: Theme.Space.s)
            if let problem {
                Label { Text(problem.text()).foregroundStyle(Theme.text) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.attention) }
                    .font(.subheadline).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            } else if InviteCode.hasForeign(code) {
                Text("Im Code kommen nur Buchstaben und Ziffern vor, aber kein I, L, O, 0 und 1.").font(.subheadline).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        Button(action: send) { if isSending { ProgressView().tint(Theme.onAccent).accessibilityLabel("Wird geprüft") } else { Text("Verbinden") } }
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
            do { try await server.signUp(invite); finish() } catch { problem = error as? ServerProblem ?? ServerProblem(.unavailable) }
        }
    }

    private func finish() {
        guard !isFinished else { return }
        isTyping = false
        model.update(\.settings, recompute: false) { $0.coach = .claude }
        isFinished = true
        done()
    }

    // MARK: Fertig

    @ViewBuilder private var finished: some View {
        heading("Alles bereit", "Frag, was du wissen willst, lass etwas eintragen oder einen Trainingsplan vorschlagen. Pläne und Mahlzeiten übernimmst immer du.")
        Button("Los geht’s") { dismiss() }.buttonStyle(.main)
    }
}

/// So groß wie der Hauptknopf daneben, nur ohne Farbe.
struct GleicherKnopf: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).foregroundStyle(Theme.text).multilineTextAlignment(.center)
            .padding(.horizontal, Theme.Space.l).padding(.vertical, Theme.Space.s)
            .frame(maxWidth: .infinity, minHeight: 50).background(Theme.cardStrong, in: .capsule).contentShape(.capsule).opacity(configuration.isPressed ? 0.75 : 1)
    }
}
