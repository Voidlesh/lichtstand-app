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
            VStack(alignment: .leading, spacing: 2) {
                Text(area.title).foregroundStyle(Theme.text)
                Text(area.content).font(.footnote).foregroundStyle(Theme.textSoft)
                if let caution = area.caution { Text(caution).font(.footnote).foregroundStyle(Theme.text) }
                if let status { Text(status).font(.footnote.weight(.semibold)).foregroundStyle(Theme.attention) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .disabled(isLocked)
    }
}

/// Weg zu den eigenen Einträgen im Journal, die man einzeln freigibt.
struct EigeneEintraege: View {
    @State private var isShown = false
    var body: some View {
        Button("Eigene Journal-Einträge auswählen") { isShown = true }.formularZeile().sheet(isPresented: $isShown) { TagebuchVerwaltenView() }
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
            } footer: { Text("\(SyncText.neverShared)\n\nAusschalten löscht den Bereich auf dem Server. Schaltest du einen Bereich neu ein, sieht ihn eine verbundene KI erst, wenn du ihn auch bei ihr erlaubst.") }
            .listRowBackground(Theme.card)
            if let problem = engine.problem, !engine.isWorking {
                Section {
                    Hinweiszeile(text: problem.copyText())
                    Button("Nochmal versuchen") { Task { await engine.run() } }.formularZeile()
                }
                .listRowBackground(Theme.card)
            }
        }
        .lichtForm(Theme.sleep).umbruchwache()
        .navigationTitle("Freigaben").navigationBarTitleDisplayMode(.inline)
    }

    private func status(_ area: ShareArea) -> String? {
        switch state[area]?.phase {
        case .deleting: "Wird gelöscht"
        case .ended: "Freigabe beendet, bitte neu einschalten"
        default: nil
        }
    }
}

/// Bereiche wählen, zustimmen, anmelden. Vorher geht nichts hinaus.
struct EigeneKIEinrichtung: View {
    private enum Step { case areas, consent, code }
    let engine: SyncEngine, done: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var server = ServerZugang.shared
    @State private var step = Step.areas
    @State private var chosen: Set<ShareArea> = []
    @State private var isSending = false

    var body: some View {
        NavigationStack {
            Group { switch step { case .areas: areas; case .consent: consent; case .code: code } }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        if step == .consent { Button("Zurück", systemImage: "chevron.left") { step = .areas } } else { Button("Schließen", systemImage: "xmark") { dismiss() } }
                    }
                }
        }
        .interactiveDismissDisabled(isSending)
        .task { await server.refreshAccess() }
    }

    // MARK: Bereiche

    private var areas: some View {
        Form {
            Section {
                ForEach(ShareArea.allCases, id: \.self) { area in
                    FreigabeZeile(area: area, isOn: Binding(get: { chosen.contains(area) }, set: { isOn in if isOn { chosen.insert(area) } else { chosen.remove(area) } }))
                    if area == .journal { EigeneEintraege() }
                }
            } header: {
                HStack(alignment: .firstTextBaseline) {
                    Text("Was darf deine KI sehen?")
                    Spacer(minLength: Theme.Space.s)
                    Button(chosen.count == ShareArea.allCases.count ? "Alle abwählen" : "Alle auswählen") { chosen = chosen.count == ShareArea.allCases.count ? [] : Set(ShareArea.allCases) }
                        .buttonStyle(TextButtonStyle(alignment: .trailing)).foregroundStyle(Theme.accent)
                }
            } footer: { Text(SyncText.neverShared) }
            .listRowBackground(Theme.card)
            Section {
                Button("Weiter") { step = .consent }.buttonStyle(.main).disabled(chosen.isEmpty)
            } footer: { if chosen.isEmpty { Text("Schalte mindestens einen Bereich ein.").padding(.horizontal, Theme.Space.l) } }
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
        }
        .lichtForm(Theme.sleep).umbruchwache()
        .navigationTitle("Freigaben")
    }

    // MARK: Zustimmung

    private var consent: some View {
        ScrollView {
            VStack(spacing: Theme.Space.xl) {
                PageTitle("Bist du einverstanden?", alignment: .center)
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    text("Die gewählten Werte der letzten 90\u{A0}Tage liegen verschlüsselt auf unserem Server in Frankfurt. Der Server kann sie lesen, sonst könnte er deiner KI nicht antworten.")
                    text("Deine KI bekommt sie, sobald sie danach fragt; dabei können die Werte über Server in den USA laufen. Was sie damit macht, regelt dein Vertrag mit ihrem Anbieter.")
                    text("Verbinde nur eine KI, der du deine Werte anvertraust.").fontWeight(.semibold)
                }
                .glassCard(padding: Theme.Space.xl)
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    Text("Du gibst frei").font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                    text(ShareArea.allCases.filter(chosen.contains).map(\.title).joined(separator: ", ")).font(.subheadline)
                    text("Das änderst du jederzeit unter „Deine eigene KI“.", Theme.textSoft).font(.footnote)
                }
                VStack(spacing: Theme.Space.m) {
                    Button("Zustimmen") { engine.giveConsent(); if server.access == .ready { finish() } else { step = .code } }.buttonStyle(.main)
                    Button("Nicht jetzt") { dismiss() }.buttonStyle(GleicherKnopf())
                }
            }
            .padding(Theme.Space.l)
        }
        .umbruchwache().pageBackground(Theme.sleep, trailing: Theme.load, strength: 0.26)
    }

    private func text(_ text: String, _ color: Color = Theme.text) -> some View {
        Text(text).foregroundStyle(color).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Anmeldung

    private var code: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: Theme.Space.xl) {
                    PageTitle(server.access == .expired ? "Anmeldung abgelaufen" : "Einladungscode", subtitle: EinladungsCode.note, alignment: .center)
                    EinladungsCode(reader: reader, isSending: $isSending, done: finish)
                }
                .padding(Theme.Space.l)
            }
        }
        .scrollDismissesKeyboard(.interactively).umbruchwache().pageBackground(Theme.sleep, trailing: Theme.load, strength: 0.26)
    }

    private func finish() {
        engine.share(ShareArea.allCases.filter(chosen.contains))
        done(); dismiss()
    }
}
