import Foundation
import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI
import UIKit

/// Eine KI verbinden: Code zeigen, warten, mit der Zahl von der Seite erlauben.
struct VerbindenView: View {
    let engine: SyncEngine, flow: PairingFlow
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var service = Service.claude

    private enum Service: CaseIterable {
        case claude, chatgpt, other
        var name: String { switch self { case .claude: "Claude"; case .chatgpt: "ChatGPT"; case .other: "Andere" } }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Space.xl) {
                    switch flow.phase {
                    case .idle, .loading: Wartezeile(text: "Dein Code wird geholt").glassCard()
                    case .waiting(let code, let expires): waiting(code, expires)
                    // Ein Fall für beides: Sonst vergäße die Ansicht nach einer Störung die Auswahl.
                    case .asking(let who), .approving(let who): ErlaubenView(engine: engine, flow: flow, who: who, isSending: flow.phase == .approving(who))
                    case .connected(let who): connected(who)
                    case .ended(let ending): stopped("Nicht verbunden", ending.text, "Neuer Code")
                    case .failed(let problem): stopped("Gerade kein Code", problem.copyText(), "Nochmal versuchen")
                    }
                }
                .padding(Theme.Space.l)
            }
            // Jeder Schritt beginnt oben: Wer es ist und die Warnung stehen zuerst da, auch wenn die Anleitung gerollt war.
            .id(step)
            .scrollDismissesKeyboard(.interactively).scrollBounceBehavior(.basedOnSize).umbruchwache()
            .pageBackground(Theme.sleep, trailing: Theme.load, strength: 0.26)
            .navigationTitle("KI verbinden").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { close() } } }
        }
        .task { if !flow.isOpen { await flow.requestCode() } }
        // Beim Zurückkommen aus der anderen App sofort nachsehen.
        .task(id: "\(flow.isOpen) \(scenePhase == .active)") { if flow.isOpen, scenePhase == .active { await flow.follow() } }
        .onChange(of: heading) { _, new in AccessibilityNotification.Announcement(new).post() }
        .interactiveDismissDisabled(flow.isOpen)
    }

    /// Fertig und abgelehnt sind erledigt. Ein offener Code läuft weiter, damit man kurz woanders nachsehen kann.
    private func close() { if !flow.isOpen { flow.reset() }; dismiss() }

    private var step: Int {
        switch flow.phase {
        case .idle, .loading, .waiting: 0
        case .asking, .approving: 1
        case .connected, .ended, .failed: 2
        }
    }

    private var heading: String {
        switch flow.phase {
        case .idle, .loading: "Dein Code wird geholt"
        case .waiting: "Wartet auf deine KI"
        case .asking(let who), .approving(let who): who.request
        case .connected(let who): "\(who.title) ist verbunden"
        case .ended(let ending): ending.text
        case .failed: "Gerade kein Code"
        }
    }

    // MARK: Code und Anleitung

    @ViewBuilder private func waiting(_ code: String, _ expires: Date) -> some View {
        HStack(spacing: Theme.Space.m) {
            ProgressView().accessibilityHidden(true)
            Text("Wartet auf deine KI").font(.headline).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        VStack(spacing: Theme.Space.s) {
            Text("Dein Code").font(.subheadline).foregroundStyle(Theme.textSoft)
            // Der Code bleibt in einer Zeile, auch in großer Schrift auf einem kleinen iPhone.
            Text(code).font(.system(.largeTitle, design: .monospaced).weight(.semibold)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.4)
                .accessibilityLabel("Dein Code: \(spelled(code))")
            TimelineView(.periodic(from: .now, by: 1)) { time in Text(rest(expires, time.date)).font(.subheadline).monospacedDigit().foregroundStyle(Theme.textSoft) }
            Button("Neuer Code") { Task { await flow.requestCode() } }.buttonStyle(TextButtonStyle()).foregroundStyle(Theme.accent)
            Text("Nenne das niemandem. Lichtstand fragt nie danach.").font(.footnote).foregroundStyle(Theme.text).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity).glassCard(padding: Theme.Space.l)
        if let problem = flow.problem { Hinweiszeile(text: problem.copyText()) }
        Text("Lass diese Seite offen und starte die Verbindung erst jetzt in deiner KI.").font(.headline).foregroundStyle(Theme.text)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        PillPicker(Service.allCases, selection: $service, wraps: true) { $0.name }
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            if service == .chatgpt { Hinweiszeile(text: "Geht nur im Browser am Computer, je nach Tarif.", symbol: "desktopcomputer", color: Theme.accent) }
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
                        Text("\(index + 1).").monospacedDigit().foregroundStyle(Theme.accent).accessibilityLabel("Schritt \(index + 1)")
                        Text(step).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .accessibilityElement(children: .combine)
                    if index == 1, let address = Abgleich.address { Adresse(text: address) }
                }
            }
        }
        .glassCard(padding: Theme.Space.l)
    }

    private var steps: [String] {
        let last = ["Bestätige das Verbinden. Es öffnet sich eine Seite\(Abgleich.page.map { " auf \($0)" } ?? ""). Gib dort deinen Code ein.", "Die Seite zeigt eine Zahl. Tippe sie hier in Lichtstand ein."]
        switch service {
        case .claude: return ["Öffne claude.ai im Browser und dort die Seite „Connectors“.", "Füge mit „Add custom connector“ einen eigenen hinzu. Als Adresse gibst du ein:"] + last
        case .chatgpt: return ["Öffne chatgpt.com im Browser und dort die Seite „Plugins“.", "Füge mit „Add custom MCP server“ einen eigenen Server hinzu. Als Adresse gibst du ein:"] + last
        case .other: return ["Öffne in deiner KI die Einstellungen für MCP-Server.", "Füge einen Server hinzu, der die Anmeldung mit OAuth benutzt. Als Adresse gibst du ein:"] + last
        }
    }

    /// Zeichen für Zeichen, sonst liest VoiceOver ein Wort vor.
    private func spelled(_ code: String) -> String { code.map { $0 == "-" ? "Strich" : String($0) }.joined(separator: ", ") }

    private func rest(_ expires: Date, _ now: Date) -> String {
        let left = max(Int(expires.timeIntervalSince(now).rounded(.up)), 0)
        return left == 0 ? "Abgelaufen" : "Gilt noch \(left / 60):\(left % 60 < 10 ? "0" : "")\(left % 60)\u{A0}Minuten"
    }

    // MARK: Ergebnis

    private func stopped(_ title: String, _ text: String, _ action: String) -> some View {
        VStack(spacing: Theme.Space.xl) {
            Image(systemName: "xmark.circle.fill").font(.system(size: 44)).foregroundStyle(Theme.attention).accessibilityHidden(true)
            PageTitle(title, subtitle: text, alignment: .center)
            Button(action) { Task { await flow.requestCode() } }.buttonStyle(.main)
        }
    }

    /// Ältere Verbindungen desselben Dienstes. Sie gelten nach dem neuen Verbinden weiter.
    private func older(_ who: AIService) -> [AIConnection] {
        let same = (engine.state.connections ?? []).filter { $0.who.kind == who.kind && $0.who.kind != .computer && !engine.state.leaving.contains($0.id) }
        return Array(same.sorted { $0.created > $1.created }.dropFirst())
    }

    @ViewBuilder private func connected(_ who: AIService) -> some View {
        Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundStyle(Theme.good).accessibilityHidden(true)
        PageTitle("\(who.title) ist verbunden", subtitle: "Frag dort zum Beispiel: „Wie habe ich diese Woche geschlafen?“ \(SyncText.schedule)", alignment: .center)
        let old = older(who)
        if !old.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                Hinweiszeile(text: old.count == 1 ? "\(who.title) war schon verbunden. Die ältere Verbindung gilt weiter, bis du sie trennst." : "\(who.title) war schon \(old.count)-mal verbunden. Die älteren Verbindungen gelten weiter, bis du sie trennst.")
                Button(old.count == 1 ? "Ältere Verbindung trennen" : "Ältere Verbindungen trennen") { for connection in old { engine.disconnect(connection) } }.buttonStyle(GleicherKnopf())
            }
            .glassCard()
        }
        Button("Fertig") { close() }.buttonStyle(.main)
    }
}

/// Adresse zum Kopieren. Sie darf umbrechen, abgeschnitten wäre sie nutzlos.
private struct Adresse: View {
    let text: String
    @State private var isCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(text).font(.system(.footnote, design: .monospaced)).foregroundStyle(Theme.text).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            Button { UIPasteboard.general.string = text; isCopied = true } label: { Label(isCopied ? "Kopiert" : "Adresse kopieren", systemImage: isCopied ? "checkmark" : "doc.on.doc") }
                .buttonStyle(TextButtonStyle()).font(.subheadline.weight(.medium)).foregroundStyle(Theme.accent)
        }
        .padding(Theme.Space.m).background(Theme.cardStrong, in: .rect(cornerRadius: Theme.Radius.small, style: .continuous))
        .task(id: isCopied) { if isCopied { try? await Task.sleep(for: .seconds(2)); isCopied = false } }
    }
}

/// Wer zugreifen möchte, was er lesen darf, und die Zahl von der Seite.
private struct ErlaubenView: View {
    let engine: SyncEngine, flow: PairingFlow
    let who: AIService, isSending: Bool
    @State private var denied: Set<ShareArea> = []
    @State private var typed = ""
    @FocusState private var isTyping: Bool

    private var areas: [ShareArea] { engine.state.shared.filter { !denied.contains($0) } }
    private var number: Int? { typed.count == 2 ? Int(typed).flatMap { (10...99).contains($0) ? $0 : nil } : nil }

    var body: some View {
        PageTitle(who.request, alignment: .center)
        Hinweiszeile(text: "Erlaube es nur, wenn du es gerade selbst gestartet hast.")
        VStack(alignment: .leading, spacing: 2) {
            Text(who.kind == .computer ? who.host : "\(who.title) · \(who.host)").font(.headline).foregroundStyle(Theme.text)
            if let name = who.calledItself { Text("nennt sich „\(name)“").font(.footnote).foregroundStyle(Theme.textSoft) }
        }
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).glassCard()
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text("Darf lesen").font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            ForEach(engine.state.shared, id: \.self) { area in
                Toggle(isOn: Binding(get: { !denied.contains(area) }, set: { isOn in if isOn { denied.remove(area) } else { denied.insert(area) } })) {
                    Text(area.title).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                }
                .toggleStyle(SchalterStil()).tint(Theme.accent).frame(minHeight: 44)
            }
            if areas.isEmpty { Text("Schalte mindestens einen Bereich ein.").font(.footnote).foregroundStyle(Theme.attention) }
        }
        .disabled(isSending).glassCard()
        VStack(spacing: Theme.Space.m) {
            Text("Welche Zahl steht auf der Seite?").font(.headline).foregroundStyle(Theme.text).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            TextField(leise: "00", text: $typed)
                .font(.system(.largeTitle, design: .monospaced).weight(.semibold)).foregroundStyle(Theme.text).multilineTextAlignment(.center)
                .keyboardType(.numberPad).focused($isTyping).accessibilityLabel("Zahl von der Seite, zwei Ziffern")
                .frame(minHeight: 56).background(Theme.cardStrong, in: .rect(cornerRadius: Theme.Radius.small, style: .continuous))
                // Mit der zweiten Ziffer geht die Tastatur weg, sonst verdeckt sie „Erlauben“.
                .onChange(of: typed) { if number != nil { isTyping = false } }
            Text("Nur eintippen, wenn du die Seite selbst geöffnet hast.\(Abgleich.page.map { " Die Zahl muss auf \($0) stehen." } ?? "") Du hast einen Versuch.")
                .font(.footnote).foregroundStyle(Theme.text).multilineTextAlignment(.center)
            if typed.count > 1, number == nil { Text("Die Zahl hat genau zwei Ziffern.").font(.footnote).foregroundStyle(Theme.attention) }
        }
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity).disabled(isSending).glassCard()
        if let problem = flow.problem { Hinweiszeile(text: "\(problem.copyText()) Es wurde noch nichts freigegeben.") }
        VStack(spacing: Theme.Space.m) {
            Button { if let number { isTyping = false; Task { await flow.approve(number: number, areas: areas) } } } label: {
                if isSending { ProgressView().tint(Theme.onAccent).accessibilityLabel("Wird erlaubt") } else { Text("Erlauben") }
            }
            .buttonStyle(.main).disabled(isSending || number == nil || areas.isEmpty)
            Button("Ablehnen") { Task { await flow.refuse() } }.buttonStyle(GleicherKnopf()).disabled(isSending)
            Button("Ich sehe keine Zahl") { Task { await flow.refuse(isStranger: true) } }.buttonStyle(TextButtonStyle()).foregroundStyle(Theme.text).disabled(isSending)
        }
    }
}
