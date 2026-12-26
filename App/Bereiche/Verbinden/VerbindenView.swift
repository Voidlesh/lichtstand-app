import Foundation
import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Eine KI verbinden: Code zeigen, warten, mit der Zahl von der Seite erlauben.
struct VerbindenView: View {
    let engine: SyncEngine, flow: PairingFlow
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var service: Dienst

    var body: some View {
        NavigationStack {
            ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: Theme.Space.xl) {
                    switch flow.phase {
                    case .idle, .loading: Wartezeile(text: "Dein Code wird geholt").glassCard()
                    case .waiting(let code, let expires): waiting(code, expires)
                    // Ein Fall für beides: Sonst vergäße die Ansicht nach einer Störung die Auswahl.
                    case .asking(let who), .approving(let who): ErlaubenView(engine: engine, flow: flow, who: who, isSending: flow.phase == .approving(who), reader: reader)
                    case .connected(let who): connected(who)
                    case .ended(let ending): stopped(flow.isCertain(ending) ? "Nicht verbunden" : "Noch nicht sicher", flow.text(of: ending), "Neuer Code", isOver: [.declined, .noNumber, .withdrawn, .server(.addressNotAllowed)].contains(ending))
                    case .failed(let problem): stopped("Gerade kein Code", problem.copyText(), "Nochmal versuchen")
                    }
                }
                .padding(Theme.Space.l)
            }
            // Jeder Schritt beginnt oben: Wer es ist und die Warnung stehen zuerst da, auch wenn die Anleitung gerollt war.
            .id(step)
            .scrollDismissesKeyboard(.interactively).scrollBounceBehavior(.basedOnSize).unterLeisteAusblenden()
            .pageBackground(Theme.sleep, trailing: Theme.load, strength: 0.26)
            }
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
        case .ended(let ending): flow.text(of: ending)
        case .failed: "Gerade kein Code"
        }
    }

    // MARK: Code und Anleitung

    @ViewBuilder private func waiting(_ code: String, _ expires: Date) -> some View {
        HStack(spacing: Theme.Space.m) {
            ProgressView().accessibilityHidden(true)
            Text.ganz("Wartet auf deine KI").font(.headline).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        VStack(spacing: Theme.Space.s) {
            Text.ganz("Dein Code").font(.subheadline).foregroundStyle(Theme.textSoft)
            // Der Code bleibt in einer Zeile, auch in großer Schrift auf einem kleinen iPhone.
            Text.ganz(code).font(.system(.largeTitle, design: .monospaced).weight(.semibold)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.4)
                .accessibilityLabel("Dein Code: \(spelled(code))")
            TimelineView(.periodic(from: .now, by: 1)) { time in Text.ganz(rest(expires, time.date)).font(.subheadline).monospacedDigit().foregroundStyle(Theme.textSoft) }
            CodeKopieren(code: code, expires: expires)
            Text.ganz(flow.codeNote).font(.footnote).foregroundStyle(Theme.text).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity).glassCard(padding: Theme.Space.l)
        if let problem = flow.problem { Hinweiszeile(text: problem.copyText()) }
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text.ganz("Starte die Verbindung erst jetzt in deiner KI.").font(.headline).foregroundStyle(Theme.text)
            Text.ganz("Du kannst in den Browser wechseln, der Code gilt weiter.").font(.subheadline).foregroundStyle(Theme.textSoft)
        }
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        PillPicker(Dienst.allCases, selection: $service, wraps: true) { $0.name }
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Text.ganz(service.note).font(.subheadline).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    // In sehr großer Schrift über dem Text: Neben der Zahl bleibt für lange Wörter zu wenig Platz.
                    let line = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Theme.Space.m))
                    line {
                        Text.ganz("\(index + 1).").monospacedDigit().foregroundStyle(Theme.accent).accessibilityLabel("Schritt \(index + 1)")
                        Text.ganz(step.text).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .accessibilityElement(children: .combine)
                    switch step.address {
                    case .page(let page): Adresse(text: page, action: "Link kopieren")
                    case .lichtstand: if let address = Abgleich.address { Adresse(text: address, action: "Adresse kopieren") }
                    case nil: EmptyView()
                    }
                }
            }
            if let help = service.help { DienstHilfe(help: help) }
        }
        .glassCard(padding: Theme.Space.l)
        Button("Neuer Code") { Task { await flow.requestCode() } }.buttonStyle(TextButtonStyle()).foregroundStyle(Theme.accent)
    }

    private var steps: [Dienst.Step] {
        service.steps + ["Sobald sich eine Seite auf \(flow.page ?? "") öffnet, gib dort deinen Code ein.", "Die Seite zeigt eine Zahl. Tippe sie hier in Lichtstand ein."].map { Dienst.Step(text: $0) }
    }

    /// Zeichen für Zeichen, sonst liest VoiceOver ein Wort vor.
    private func spelled(_ code: String) -> String { code.map { $0 == "-" ? "Strich" : String($0) }.joined(separator: ", ") }

    private func rest(_ expires: Date, _ now: Date) -> String {
        let left = max(Int(expires.timeIntervalSince(now).rounded(.up)), 0)
        return left == 0 ? "Abgelaufen" : "Gilt noch \(left / 60):\(left % 60 < 10 ? "0" : "")\(left % 60)\u{A0}Minuten"
    }

    // MARK: Ergebnis

    private func heading(_ symbol: String, _ color: Color, _ title: String, _ text: String?) -> some View {
        VStack(spacing: Theme.Space.s) {
            LightOrb(isMoving: true).frame(width: 84, height: 84).accessibilityHidden(true)
            // In sehr großer Schrift bricht der Titel um, daneben sähe das Zeichen verrutscht aus.
            let line = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Theme.Space.s)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Theme.Space.s))
            line { Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true); Text.ganz(title) }
                .font(.pageTitle).foregroundStyle(Theme.text).multilineTextAlignment(.center).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            if let text { Text.ganz(text).font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft).multilineTextAlignment(.center) }
        }
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity)
    }

    /// `isOver`: Ein neuer Code hilft wahrscheinlich nicht. Dann ist „Fertig“ der Hauptknopf.
    @ViewBuilder private func stopped(_ title: String, _ text: String, _ action: String, isOver: Bool = false) -> some View {
        heading("xmark.circle.fill", Theme.attention, title, text)
        VStack(spacing: Theme.Space.m) {
            if isOver {
                Button("Fertig") { close() }.buttonStyle(.main)
                Button(ganz: action) { Task { await flow.requestCode() } }.buttonStyle(TextButtonStyle()).foregroundStyle(Theme.text)
            } else {
                Button(ganz: action) { Task { await flow.requestCode() } }.buttonStyle(.main)
            }
        }
    }

    /// Ältere Verbindungen desselben Dienstes. Sie gelten nach dem neuen Verbinden weiter.
    private func older(_ who: AIService) -> [AIConnection] {
        let same = (engine.state.connections ?? []).filter { $0.who.kind == who.kind && $0.who.kind != .computer && !engine.leaving.contains($0.id) }
        return Array(same.sorted { $0.created > $1.created }.dropFirst())
    }

    @ViewBuilder private func connected(_ who: AIService) -> some View {
        heading("checkmark.circle.fill", Theme.good, "\(who.title) ist verbunden", nil)
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            if let use = use(who) { paragraph("Bevor du fragst", use) }
            if let example = flow.example { paragraph("Frag zum Beispiel", "„\(example)“") }
            paragraph("Welche Werte deine KI sieht", SyncText.schedule)
        }
        .glassCard(padding: Theme.Space.l)
        let old = older(who)
        if !old.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                Hinweiszeile(text: old.count == 1 ? "Es gibt noch eine ältere Verbindung mit \(who.title). Sie gilt weiter, bis du sie trennst." : "Es gibt noch \(old.count) ältere Verbindungen mit \(who.title). Sie gelten weiter, bis du sie trennst.")
                Button(ganz: old.count == 1 ? "Ältere Verbindung trennen" : "Ältere Verbindungen trennen") { for connection in old { engine.disconnect(connection) } }.buttonStyle(GleicherKnopf())
            }
            .glassCard()
        }
        Button("Fertig") { close() }.buttonStyle(.main)
    }

    /// Verbunden heißt nicht, dass jede Unterhaltung Lichtstand schon benutzt.
    private func use(_ who: AIService) -> String? {
        switch who.kind {
        case .claude: "Schalte Lichtstand in jeder Unterhaltung ein: Tippe auf „+“, dann auf „Connectoren“ oder „Connectors“."
        case .chatgpt: "Installiere das Plugin, falls es noch fehlt. Beginne dann ein neues Gespräch, tippe „@“ ein und wähle das Plugin. Mach das auch später bei jeder Frage nach neuen Werten."
        case .computer: nil
        }
    }

    private func paragraph(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text.ganz(title).font(.headline).foregroundStyle(Theme.text)
            Text.ganz(text).font(.subheadline).foregroundStyle(Theme.text)
        }
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

/// Der Code für den Browser auf demselben iPhone. Er bleibt auf diesem Gerät und verschwindet mit seiner Gültigkeit aus der Zwischenablage.
private struct CodeKopieren: View {
    let code: String, expires: Date
    @State private var isCopied = false

    var body: some View {
        Button {
            UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: code]], options: [.localOnly: true, .expirationDate: expires]); isCopied = true
        } label: { Label(ganz: isCopied ? "Kopiert" : "Code kopieren", systemImage: isCopied ? "checkmark" : "doc.on.doc").labelStyle(ZeichenUeberText()) }
            .buttonStyle(TextButtonStyle()).font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
            .task(id: isCopied) { if isCopied { try? await Task.sleep(for: .seconds(3)); isCopied = false } }
    }
}

/// Adresse zum Kopieren. Sie darf umbrechen, abgeschnitten wäre sie nutzlos.
private struct Adresse: View {
    let text: String, action: String
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            // Nicht markierbar: Kopiert wird nur mit dem Knopf, die Anzeige enthält unsichtbare Umbruchstellen.
            Text.ganz(text.breakableAddress).accessibilityLabel(text).font(.system(.footnote, design: .monospaced)).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            Button { UIPasteboard.general.string = text; isCopied = true } label: { Label(ganz: isCopied ? "Kopiert" : action, systemImage: isCopied ? "checkmark" : "doc.on.doc").labelStyle(ZeichenUeberText()) }
                .buttonStyle(TextButtonStyle()).font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
        }
        // Der Knopf bringt unten schon Luft mit, in sehr großer Schrift füllt er seine Fläche ganz.
        .padding([.top, .horizontal], Theme.Space.m).padding(.bottom, typeSize.isAccessibilitySize ? Theme.Space.m : 0).background(Theme.cardStrong, in: .rect(cornerRadius: Theme.Radius.small, style: .continuous))
        .task(id: isCopied) { if isCopied { try? await Task.sleep(for: .seconds(3)); isCopied = false } }
    }
}

/// Wer zugreifen möchte, was er lesen und ändern darf, und die Zahl von der Seite.
private struct ErlaubenView: View {
    let engine: SyncEngine, flow: PairingFlow
    let who: AIService, isSending: Bool, reader: ScrollViewProxy
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let numberID = "zahl"
    @State private var denied: Set<ShareArea> = []
    /// Ändern ist nie vorausgewählt.
    @State private var writing: Set<ShareArea> = []
    @State private var typed = ""
    @FocusState private var isTyping: Bool

    private var areas: [ShareArea] { engine.state.shared.filter { !denied.contains($0) } }
    private var changeable: [ShareArea] { ShareArea.changeable.filter(areas.contains) }
    private var value: Int? { typed.count == 2 ? Int(typed).flatMap { (10...99).contains($0) ? $0 : nil } : nil }

    var body: some View {
        PageTitle(who.request, alignment: .center)
        // Bei vielen Bereichen liegt die Karte mit der Zahl und der ganzen Warnung unter dem Rand.
        Hinweiszeile(text: "Hast du das gerade selbst gestartet? Wenn nicht, lehne es ab.").glassCard()
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text.ganz("Darf lesen").font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            ForEach(engine.state.shared, id: \.self) { area in
                Toggle(isOn: Binding(get: { !denied.contains(area) }, set: { isOn in if isOn { denied.remove(area) } else { denied.insert(area); writing.remove(area) } })) {
                    Text.ganz(area.title).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                }
                .toggleStyle(SchalterStil()).tint(Theme.accent).frame(minHeight: 44)
            }
            if areas.isEmpty { Text.ganz("Schalte mindestens einen Bereich ein.").font(.footnote).foregroundStyle(Theme.attention) }
        }
        // Ging schon ein Erlauben hinaus, gilt vielleicht diese Auswahl. Eine andere würde etwas Falsches zeigen.
        .disabled(isSending || flow.isUnclear).glassCard()
        if !changeable.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                Text.ganz("Darf ändern").font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                AendernSchalter(areas: changeable, writing: writing) { area, isOn in if isOn { writing.insert(area) } else { writing.remove(area) } }
                    .toggleStyle(SchalterStil()).tint(Theme.accent).frame(minHeight: 44)
                Text.ganz("\(ChangeRights.note(changeable, skipsAsking: false)) Du kannst das später jederzeit umstellen.").font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            }
            .disabled(isSending || flow.isUnclear).glassCard()
        }
        number
        if let problem = flow.problem { Hinweiszeile(text: "\(problem.copyText()) \(flow.isUnclear ? "Lichtstand weiß noch nicht, ob dein Erlauben angekommen ist. Tippe noch einmal auf „Erlauben“. Lehnst du ab, trennt Lichtstand die Verbindung, falls sie schon besteht." : "Es wurde noch nichts freigegeben.")") }
        VStack(spacing: Theme.Space.m) {
            Button { if let value { isTyping = false; Task { await flow.approve(number: value, areas: areas, writing: changeable.filter(writing.contains)) } } } label: {
                if isSending { ProgressView().tint(Theme.onAccent).accessibilityLabel("Wird erlaubt") } else { Text.ganz("Erlauben") }
            }
            .buttonStyle(.main).disabled(isSending || value == nil || areas.isEmpty)
            Button("Ablehnen") { Task { await flow.refuse() } }.buttonStyle(GleicherKnopf()).disabled(isSending)
            Button(ganz: "Ich sehe keine Zahl") { Task { await flow.refuse(isStranger: true) } }.buttonStyle(TextButtonStyle()).foregroundStyle(Theme.text).disabled(isSending)
        }
    }

    private func origin(_ host: String) -> String { who.kind == .computer ? "\(host), ein Computer, keine Webseite" : "\(who.title) · \(host)" }

    /// Wer es ist, die Warnung und das Feld gehören in eine Karte: Mit offener Tastatur ist auf einem kleinen iPhone nur sie zu sehen.
    private var number: some View {
        VStack(spacing: Theme.Space.s) {
            Text.ganz(who.kind == .computer ? "Welche Zahl zeigt die Seite für dieses Programm?" : "Welche Zahl zeigt die Seite für \(who.title)?").font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            VStack(spacing: 2) {
                Text.ganz(origin(who.host.breakableAddress)).accessibilityLabel(origin(who.host)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                if let name = who.calledItself { Text.ganz("nennt sich „\(name)“").font(.footnote).foregroundStyle(Theme.textSoft) }
            }
            Hinweiszeile(text: "Erlaube es nur, wenn du es gerade selbst gestartet hast.")
            Text.ganz(flow.numberNote).font(.footnote).foregroundStyle(Theme.text).frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
            TextField(leise: "00", text: $typed)
                .font(.system(.largeTitle, design: .monospaced).weight(.semibold)).foregroundStyle(Theme.text)
                .keyboardType(.numberPad).focused($isTyping).accessibilityLabel("Zahl von der Seite, zwei Ziffern")
                .frame(minHeight: 56).background(Theme.cardStrong, in: .rect(cornerRadius: Theme.Radius.small, style: .continuous)).tippKasten($isTyping)
                // Mit der zweiten Ziffer geht die Tastatur weg, sonst verdeckt sie „Erlauben“.
                .onChange(of: typed) { if value != nil { isTyping = false } }
            if typed.count > 1, value == nil { Text.ganz("Die Zahl hat genau zwei Ziffern.").font(.footnote).foregroundStyle(Theme.attention) }
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity).disabled(isSending).glassCard().id(Self.numberID)
        .task(id: isTyping) {
            guard isTyping else { return }
            try? await Task.sleep(for: .milliseconds(400))      // bis die Tastatur steht
            if !Task.isCancelled { withAnimation(reduceMotion ? nil : .default) { reader.scrollTo(Self.numberID, anchor: .bottom) } }
        }
    }
}
