import Foundation
import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Eine verbundene KI: seit wann, zuletzt benutzt, was sie lesen und ändern darf, trennen.
struct VerbindungView: View {
    let engine: SyncEngine, id: String, isDemo: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var asksToLeave = false
    @State private var isSaving = false
    @State private var message: String?
    /// Dasselbe für „Darf ändern“, damit es beim richtigen Schalter steht.
    @State private var isSavingRight = false
    @State private var rightMessage: String?

    /// Ohne Anmeldung kommt hier nichts mehr an, auch wenn sie erst abläuft, während die Seite offen ist.
    private var isExpired: Bool { ServerZugang.shared.access == .expired }
    private var connection: AIConnection? { engine.state.connections?.first { $0.id == id } }

    var body: some View {
        Form {
            if let connection {
                facts(connection)
                rights(connection)
                changing(connection)
                leave(connection)
            }
        }
        .unterLeisteAusblenden().lichtForm(Theme.sleep).umbruchwache()
        .navigationTitle(connection?.who.title ?? "Verbindung").navigationBarTitleDisplayMode(.inline)
        // Getrennt, hier oder über „Übertragung beenden“.
        .onChange(of: connection == nil || engine.leaving.contains(id), initial: true) { _, isGone in if isGone { dismiss() } }
    }

    private func facts(_ connection: AIConnection) -> some View {
        Section {
            ValueLine("Verbunden seit", SyncText.moment(connection.created, today: model.day))
            ValueLine("Zuletzt benutzt", connection.lastUsed.map { SyncText.moment($0, today: model.day) } ?? "noch nie")
            ValueLine("Adresse", connection.who.host.breakableAddress + (connection.who.kind == .computer ? ", ein Computer" : ""))
                .accessibilityElement(children: .ignore).accessibilityLabel("Adresse, \(connection.who.host)" + (connection.who.kind == .computer ? ", ein Computer" : ""))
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
            if isSaving, !isSavingRight { Wartezeile(text: "Wird geändert") } else if let message { Hinweiszeile(text: message) }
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
            // Was sie nicht mehr lesen darf, ändert sie auch nicht mehr.
            message = await engine.set(connection, to: areas, writing: connection.mayChange.filter(areas.contains))
        }
    }

    private func changing(_ connection: AIConnection) -> some View {
        let areas = ShareArea.changeable.filter { connection.areas.contains($0) }, writing = connection.mayChange
        return Section {
            AendernSchalter(areas: areas, writing: Set(writing)) { area, isOn in allow(area, isOn, connection) }.disabled(isSaving || isDemo || isExpired)
            if areas.isEmpty { Text.ganz("Dafür muss sie zuerst Training, Ernährung oder Journal lesen dürfen.").foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true) }
            if writing.contains(.training) {
                Toggle(isOn: Binding(get: { connection.skipsAsking }, set: { engine.setSkipsAsking(connection, $0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text.ganz("Planänderungen ohne Nachfrage").foregroundStyle(Theme.text)
                        Text.ganz("Gilt ab dem nächsten Vorschlag. Was schon wartet, entscheidest du selbst. Hast du etwas inzwischen geändert, fragt Lichtstand trotzdem.").font(.footnote).foregroundStyle(Theme.textSoft)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .disabled(isDemo || isExpired)
            }
            if connection.isWaitingForServer, !isSaving { Hinweiszeile(text: "Ausgeschaltet. Der Server weiß es noch nicht, aber Lichtstand führt nichts mehr aus.") }
            if isSavingRight { Wartezeile(text: "Wird geändert") } else if let rightMessage { Hinweiszeile(text: rightMessage) }
        } header: { Text.ganz("Darf ändern") } footer: { if !areas.isEmpty { Text.ganz("\(ChangeRights.note(areas, skipsAsking: connection.skipsAsking && writing.contains(.training))) Schaltest du etwas aus, verschwinden offene Vorschläge dazu.") } }
        .listRowBackground(Theme.card)
    }

    /// Einschalten gilt erst mit der Antwort des Servers, Ausschalten sofort.
    private func allow(_ area: ShareArea, _ isOn: Bool, _ connection: AIConnection) {
        let writing = ShareArea.changeable.filter { $0 == area ? isOn : connection.mayChange.contains($0) }
        isSaving = true; isSavingRight = true; rightMessage = nil; message = nil
        Task {
            defer { isSaving = false; isSavingRight = false }
            let problem = await engine.set(connection, to: connection.areas, writing: writing)
            // Beim Ausschalten steht schon da, dass es hier gilt.
            if isOn { rightMessage = problem }
        }
    }

    private func leave(_ connection: AIConnection) -> some View {
        Section {
            Button(role: .destructive) { asksToLeave = true } label: { FarbLabel("Trennen", "xmark", Theme.alert) }
                .disabled(isExpired)
                .rueckfrage("\(connection.who.title) trennen?", isPresented: $asksToLeave) {
                    Button("Verbindung trennen", role: .destructive) { engine.disconnect(connection) }
                    Button("Abbrechen", role: .cancel) { asksToLeave = false }
                } message: {
                    Text.ganz("Diese KI bekommt dann keine Werte mehr. Was sie schon gelesen hat, kann Lichtstand nicht zurückholen. Offene Vorschläge von ihr verschwinden.")
                }
        } footer: { Text.ganz(isExpired ? "Deine Anmeldung ist abgelaufen, trennen geht von hier nicht mehr. Entferne Lichtstand in dieser KI." : "Danach kannst du Lichtstand auch \(connection.who.kind == .computer ? "in diesem Programm" : "in \(connection.who.title)") entfernen.") }
        .listRowBackground(Theme.card)
    }
}
