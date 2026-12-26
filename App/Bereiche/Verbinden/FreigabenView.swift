import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Ein Bereich mit Schalter, Inhalt und dem, was man vorher wissen muss.
struct FreigabeZeile: View {
    let area: ShareArea
    @Binding var isOn: Bool
    /// „Wird gelöscht“: So lange lässt sich nichts umschalten.
    var status: String?
    var isLocked = false

    var body: some View {
        Toggle(isOn: $isOn) {
            GanzePunkte { VStack(alignment: .leading, spacing: 2) {
                Text.ganz(area.title).foregroundStyle(Theme.text)
                Text.ganz(area.content).font(.footnote).foregroundStyle(Theme.textSoft)
                if let caution = area.caution { Text.ganz(caution).font(.footnote).foregroundStyle(Theme.text) }
                if let status { Text.ganz(status).font(.footnote.weight(.semibold)).foregroundStyle(Theme.attention) }
            }
            .fixedSize(horizontal: false, vertical: true) }
        }
        .disabled(isLocked)
    }
}

/// Rundet die Höhe auf ganze Punkte auf. Ist eine Zeile der Liste ein Drittel Punkt zu hoch, schaut zwischen ihr und der nächsten der dunkle Seitengrund durch.
private struct GanzePunkte: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(proposal) ?? .zero
        return CGSize(width: size.width, height: size.height.rounded(.up))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: proposal.height))
    }
}

/// Weg zu den eigenen Einträgen im Journal, die man einzeln freigibt.
struct EigeneEintraege: View {
    @State private var isShown = false
    var body: some View {
        Button("Eigene Journal-Einträge auswählen") { isShown = true }.formularZeile().sheet(isPresented: $isShown) { TagebuchFreigabeView() }
    }
}

/// Freigaben nach der Einrichtung. Jeder Schalter wirkt sofort.
struct FreigabenView: View {
    let engine: SyncEngine
    private var state: SyncState { engine.state }

    var body: some View {
        Form {
            Section {
                ForEach(ShareArea.allCases, id: \.self) { area in
                    FreigabeZeile(area: area, isOn: Binding(get: { state[area]?.phase == .on }, set: { isOn in if isOn { engine.share([area]) } else { engine.stopSharing(area) } }),
                                  status: status(area), isLocked: !engine.mayShare(area))
                    if area == .journal { EigeneEintraege() }
                }
            } footer: { Text.ganz("\(SyncText.neverShared)\n\nAusschalten löscht den Bereich auf dem Server. Schaltest du einen Bereich neu ein, sieht ihn eine verbundene KI erst, wenn du ihn auch bei ihr erlaubst.") }
            .listRowBackground(Theme.card)
            if let problem = engine.problem, !engine.isWorking {
                Section {
                    Hinweiszeile(text: problem.copyText())
                    Button("Nochmal versuchen") { Task { await engine.run() } }.formularZeile()
                }
                .listRowBackground(Theme.card)
            }
        }
        .unterLeisteAusblenden().lichtForm(Theme.sleep).umbruchwache()
        .navigationTitle("Freigaben").navigationBarTitleDisplayMode(.inline)
    }

    private func status(_ area: ShareArea) -> String? {
        if engine.deleting.contains(area) { return engine.problem?.code == .offline ? "Wird gelöscht, sobald Internet da ist. Bis dahin kann deine KI ihn noch lesen." : "Wird gelöscht" }
        return switch state[area]?.phase {
        case .ended: "Vom Server beendet. Deine KI sieht den Bereich nicht mehr."
        case .on: state[area]?.problem.map { "Nicht übertragen. \($0.copyText())" }
        case nil: nil
        }
    }
}

/// Bereiche wählen, zustimmen, anmelden. Vorher geht nichts hinaus.
struct EigeneKIEinrichtung: View {
    private enum Step { case areas, consent, code }
    let engine: SyncEngine
    @Binding var service: Dienst
    let done: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var server = ServerZugang.shared
    @State private var step = Step.areas
    @State private var chosen: Set<ShareArea> = []
    @State private var isSending = false
    @State private var isFinishing = false
    @State private var problem: ServerProblem?

    var body: some View {
        NavigationStack {
            Group { switch step { case .areas: areas; case .consent: consent; case .code: code } }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        if step == .consent { Button("Zurück", systemImage: "chevron.left") { step = .areas; engine.disagree() } } else { Button("Schließen", systemImage: "xmark") { dismiss() } }
                    }
                }
        }
        .interactiveDismissDisabled(isSending || isFinishing)
        // Wer abbricht, hat nicht zugestimmt.
        .onDisappear { engine.disagree() }
        .task { await server.refreshAccess() }
    }

    // MARK: Bereiche

    private var areas: some View {
        Form {
            Section {
                PillPicker(Dienst.allCases, selection: $service, wraps: true) { $0.name }.listRowInsets(EdgeInsets(top: Theme.Space.m, leading: Theme.Space.l, bottom: Theme.Space.s, trailing: Theme.Space.l))
                    // Sonst beginnt die Linie darunter erst beim Text der ersten Auswahl.
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                Text.ganz(service.note).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                if let help = service.help { DienstHilfe(help: help) }
            } header: { Text.ganz("Welche KI möchtest du verbinden?") }
            .listRowBackground(Theme.card)
            Section {
                ForEach(ShareArea.allCases, id: \.self) { area in
                    FreigabeZeile(area: area, isOn: Binding(get: { chosen.contains(area) }, set: { isOn in if isOn { chosen.insert(area) } else { chosen.remove(area) } }))
                    if area == .journal { EigeneEintraege() }
                }
            } header: {
                HStack(alignment: .firstTextBaseline) {
                    Text.ganz("Was darf deine KI sehen?")
                    Spacer(minLength: Theme.Space.s)
                    Button(chosen.count == ShareArea.allCases.count ? "Alle abwählen" : "Alle auswählen") { chosen = chosen.count == ShareArea.allCases.count ? [] : Set(ShareArea.allCases) }
                        .buttonStyle(TextButtonStyle(alignment: .trailing)).foregroundStyle(Theme.accent)
                }
            } footer: { Text.ganz(SyncText.neverShared) }
            .listRowBackground(Theme.card)
            Section {
                Button("Weiter") { step = .consent }.buttonStyle(.main).disabled(chosen.isEmpty)
            } footer: { if chosen.isEmpty { Text.ganz("Schalte mindestens einen Bereich ein.").padding(.horizontal, Theme.Space.l) } }
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
        }
        .unterLeisteAusblenden().lichtForm(Theme.sleep).umbruchwache()
        .navigationTitle("Freigaben")
    }

    // MARK: Zustimmung

    private var consent: some View {
        ScrollView {
            VStack(spacing: Theme.Space.xl) {
                PageTitle("Bist du einverstanden?", alignment: .center)
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    text("Die gewählten Werte der letzten 90\u{A0}Tage kommen verschlüsselt auf unseren Server in Frankfurt. Der Server kann sie lesen, sonst könnte er deiner KI nicht antworten.")
                    text("Deine KI bekommt sie, sobald sie danach fragt; dabei können die Werte über Server in den USA laufen. Was sie damit macht, regelt dein Vertrag mit ihrem Anbieter.")
                    text("Verbinde nur eine KI, der du deine Werte anvertraust.").fontWeight(.semibold)
                }
                .glassCard(padding: Theme.Space.xl)
                Hinausliste(leaves: leaves, stays: Hinausliste.never + ["Notizen und Gespräche mit dem Assistenten", Hinausliste.ownEntries], note: chosen.contains(.journal) ? "Anders als beim Assistenten gehören „Schmerzen“ und „Krank gefühlt“ hier zum Journal und gehen mit hinaus." : nil)
                text("Das änderst du jederzeit unter „Deine eigene KI“.", Theme.textSoft).font(.footnote)
                if let problem { Hinweiszeile(text: "Nicht eingerichtet. \(problem.copyText())") }
                VStack(spacing: Theme.Space.m) {
                    Button("Zustimmen") { engine.agree(); if server.access == .ready { finish() } else { step = .code } }.buttonStyle(.main).disabled(isFinishing)
                    Button("Nicht jetzt") { dismiss() }.buttonStyle(GleicherKnopf())
                }
            }
            .padding(Theme.Space.l)
        }
        .unterLeisteAusblenden().umbruchwache().pageBackground(Theme.sleep, trailing: Theme.load, strength: 0.26)
    }

    /// Je Bereich, was darin steht. Beim Journal gehört dazu mehr als beim Assistenten.
    private var leaves: [String] {
        ShareArea.allCases.filter(chosen.contains).map { "\($0.title): \($0.content)\($0 == .journal ? ", auch „Schmerzen“ und „Krank gefühlt“" : "")" }
    }

    private func text(_ text: String, _ color: Color = Theme.text) -> some View {
        Text.ganz(text).foregroundStyle(color).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Anmeldung

    private var code: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: Theme.Space.xl) {
                    LightOrb(isMoving: true).frame(width: 84, height: 84).padding(.top, Theme.Space.s).accessibilityHidden(true)
                    PageTitle(server.access == .expired ? "Anmeldung abgelaufen" : "Einladungscode", subtitle: EinladungsCode.note(isExpired: server.access == .expired), alignment: .center)
                    EinladungsCode(reader: reader, isSending: $isSending, done: finish)
                }
                .padding(Theme.Space.l)
            }
        }
        .scrollDismissesKeyboard(.interactively).unterLeisteAusblenden().umbruchwache().pageBackground(Theme.sleep, trailing: Theme.load, strength: 0.26)
    }

    /// Zustimmung und Auswahl gelten ab hier, für genau diese Anmeldung.
    private func finish() {
        guard !isFinishing else { return }
        isFinishing = true; problem = nil
        Task {
            defer { isFinishing = false }
            do { try await engine.setUp(ShareArea.allCases.filter(chosen.contains)); done(); dismiss() } catch {
                problem = error as? ServerProblem ?? ServerProblem(.unavailable); step = .consent
            }
        }
    }
}

/// Link zur Hilfeseite des Dienstes. Öffnet den Browser.
struct DienstHilfe: View {
    let help: (title: String, url: URL)
    var body: some View {
        Link(destination: help.url) {
            Label { Text.ganz(help.title).underline() } icon: { Image(systemName: "arrow.up.right.square").accessibilityHidden(true) }
                .labelStyle(ZeichenUeberText()).foregroundStyle(Theme.text).tapArea()
        }
    }
}
