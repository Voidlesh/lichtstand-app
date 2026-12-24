import Foundation
import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Eine verbundene KI: seit wann, zuletzt benutzt, was sie lesen darf, trennen.
struct VerbindungView: View {
    let engine: SyncEngine, id: String
    @Environment(\.dismiss) private var dismiss
    @State private var asksToLeave = false
    @State private var isSaving = false
    @State private var message: String?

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
        .onChange(of: connection == nil || engine.state.leaving.contains(id), initial: true) { _, isGone in if isGone { dismiss() } }
    }

    private func facts(_ connection: AIConnection) -> some View {
        Section {
            ValueLine("Verbunden seit", SyncText.moment(connection.created, now: Date()))
            ValueLine("Zuletzt benutzt", connection.lastUsed.map { SyncText.moment($0, now: Date()) } ?? "noch nie")
            ValueLine("Adresse", connection.who.host)
            if let name = connection.who.calledItself { ValueLine("Nennt sich", "„\(name)“") }
        }
        .listRowBackground(Theme.card)
    }

    private func rights(_ connection: AIConnection) -> some View {
        Section {
            ForEach(engine.state.shared, id: \.self) { area in
                Toggle(isOn: Binding(get: { connection.areas.contains(area) }, set: { set(area, $0, connection) })) { Text(area.title).foregroundStyle(Theme.text) }.disabled(isSaving)
            }
            if engine.state.shared.isEmpty { Text("Es ist kein Bereich freigegeben.").foregroundStyle(Theme.textSoft) }
            if isSaving { Wartezeile(text: "Wird geändert") } else if let message { Hinweiszeile(text: message) }
        } header: { Text("Darf lesen") } footer: { Text("Gilt ab der nächsten Frage. Hier stehen nur Bereiche, die du freigegeben hast.") }
        .listRowBackground(Theme.card)
    }

    /// Der Schalter springt erst um, wenn der Server es bestätigt hat.
    private func set(_ area: ShareArea, _ isOn: Bool, _ connection: AIConnection) {
        let areas = ShareArea.allCases.filter { $0 == area ? isOn : connection.areas.contains($0) && engine.state.shared.contains($0) }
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
                .confirmationDialog("\(connection.who.title) trennen?", isPresented: $asksToLeave, titleVisibility: .visible) { Button("Verbindung trennen", role: .destructive) { engine.disconnect(connection) } } message: {
                    Text("Diese KI bekommt dann keine Werte mehr. Was sie schon gelesen hat, kann Lichtstand nicht zurückholen.")
                }
        } footer: { Text("Danach kannst du sie auch in deiner KI entfernen.") }
        .listRowBackground(Theme.card)
    }
}
