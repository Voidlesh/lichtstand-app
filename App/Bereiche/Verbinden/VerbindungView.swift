import Foundation
import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Eine verbundene KI: seit wann, zuletzt benutzt, was sie lesen darf, trennen.
struct VerbindungView: View {
    let engine: SyncEngine, id: String, isDemo: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var asksToLeave = false
    @State private var isSaving = false
    @State private var message: String?

    /// Ohne Anmeldung kommt hier nichts mehr an, auch wenn sie erst abläuft, während die Seite offen ist.
    private var isExpired: Bool { ServerZugang.shared.access == .expired }
    private var connection: AIConnection? { engine.state.connections?.first { $0.id == id } }

    var body: some View {
        Form {
            if let connection {
                facts(connection)
                rights(connection)
                leave(connection)
            }
        }
        .lichtForm(Theme.sleep).umbruchwache()
        .navigationTitle(connection?.who.title ?? "Verbindung").navigationBarTitleDisplayMode(.inline)
        // Getrennt, hier oder über „Übertragung beenden“.
        .onChange(of: connection == nil || engine.leaving.contains(id), initial: true) { _, isGone in if isGone { dismiss() } }
    }

    private func facts(_ connection: AIConnection) -> some View {
        Section {
            ValueLine("Verbunden seit", SyncText.moment(connection.created, today: model.day))
            ValueLine("Zuletzt benutzt", connection.lastUsed.map { SyncText.moment($0, today: model.day) } ?? "noch nie")
            ValueLine("Adresse", connection.who.kind == .computer ? "\(connection.who.host), ein Computer" : connection.who.host)
            if let name = connection.who.calledItself { ValueLine("Nennt sich", "„\(name)“") }
        }
        .listRowBackground(Theme.card)
    }

    /// Immer alle Rechte, auch für Bereiche, die hier nicht freigegeben sind: Dort könnte noch eine alte Kopie liegen.
    private func rights(_ connection: AIConnection) -> some View {
        let shared = engine.state.shared, areas = ShareArea.allCases.filter { shared.contains($0) || connection.areas.contains($0) }
        return Section {
            ForEach(areas, id: \.self) { area in
                Toggle(isOn: Binding(get: { connection.areas.contains(area) }, set: { set(area, $0, connection) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text.ganz(area.title).foregroundStyle(Theme.text)
                        if !shared.contains(area) { Text.ganz("Hier nicht freigegeben. Auf dem Server kann noch eine alte Kopie liegen.").font(.footnote).foregroundStyle(Theme.textSoft) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .disabled(isSaving || isDemo || isExpired || (!shared.contains(area) && !connection.areas.contains(area)))
            }
            if areas.isEmpty { Text.ganz("Es ist kein Bereich freigegeben.").foregroundStyle(Theme.textSoft) }
            if isSaving { Wartezeile(text: "Wird geändert") } else if let message { Hinweiszeile(text: message) }
        } header: { Text.ganz("Darf lesen") } footer: { Text.ganz(isDemo ? "Ändern kannst du das erst ohne Demo-Modus. Trennen geht auch jetzt." : engine.state.hasConsent ? "Gilt ab der nächsten Frage. Weitere Bereiche schaltest du zuerst unter „Freigaben“ ein." : "Gilt ab der nächsten Frage. Weitere Bereiche wählst du, wenn du neu einrichtest.") }
        .listRowBackground(Theme.card)
    }

    /// Der Schalter springt erst um, wenn der Server es bestätigt hat.
    private func set(_ area: ShareArea, _ isOn: Bool, _ connection: AIConnection) {
        let areas = ShareArea.allCases.filter { $0 == area ? isOn : connection.areas.contains($0) }
        guard !areas.isEmpty else { message = "Ein Bereich muss an bleiben. Soll diese KI nichts mehr sehen, trenne sie."; return }
        isSaving = true; message = nil
        Task {
            defer { isSaving = false }
            do { try await engine.change(connection, to: areas) } catch { message = "Nicht geändert. \((error as? ServerProblem ?? ServerProblem(.unavailable)).copyText())" }
        }
    }

    private func leave(_ connection: AIConnection) -> some View {
        Section {
            Button(role: .destructive) { asksToLeave = true } label: { FarbLabel("Trennen", "xmark", Theme.alert) }
                .disabled(isExpired)
                .confirmationDialog("\(connection.who.title) trennen?", isPresented: $asksToLeave, titleVisibility: .visible) { Button("Verbindung trennen", role: .destructive) { engine.disconnect(connection) } } message: {
                    Text.ganz("Diese KI bekommt dann keine Werte mehr. Was sie schon gelesen hat, kann Lichtstand nicht zurückholen.")
                }
        } footer: { Text.ganz(isExpired ? "Deine Anmeldung ist abgelaufen, trennen geht von hier nicht mehr. Entferne Lichtstand in dieser KI." : "Danach kannst du Lichtstand auch \(connection.who.kind == .computer ? "in diesem Programm" : "in \(connection.who.title)") entfernen.") }
        .listRowBackground(Theme.card)
    }
}
