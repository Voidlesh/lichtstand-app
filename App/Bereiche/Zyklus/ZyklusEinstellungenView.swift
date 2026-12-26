import LichtstandHealth
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Einschalten, Schätzen, Übersicht und Rechte des Zykluskalenders.
struct ZyklusEinstellungenView: View {
    @Environment(AppModel.self) private var model
    @State private var isWorking = false

    var body: some View {
        Form {
            if model.data.settings.cycle.isOn { settings } else { welcome }
        }
        .lichtForm()
        .navigationTitle("Zyklus").navigationBarTitleDisplayMode(.inline)
    }

    private var welcome: some View {
        Section {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                Label {
                    Text.ganz("Zykluskalender").font(.headline).foregroundStyle(Theme.text)
                } icon: { Image(systemName: "calendar").foregroundStyle(Theme.food) }
                Text.ganz(ZyklusText.intro).font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
                ForEach(ZyklusText.points, id: \.self) { point in
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                        Text("•").accessibilityHidden(true)
                        Text.ganz(point).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.subheadline).foregroundStyle(Theme.textSoft)
                }
                Button(action: turnOn) {
                    HStack(spacing: Theme.Space.s) {
                        if isWorking { ProgressView().tint(Theme.onAccent) }
                        Text.ganz("Zyklus einschalten")
                    }
                }
                .buttonStyle(.main).disabled(isWorking)
            }
            .padding(.vertical, Theme.Space.s)
        }
        .listRowBackground(Theme.card)
    }

    @ViewBuilder private var settings: some View {
        Section {
            Toggle(isOn: Binding(get: { model.data.settings.cycle.isOn }, set: { on in Task { await model.setCycleOn(on) } })) {
                FarbLabel("Zykluskalender", "calendar", Theme.food)
            }
        } footer: { Text.ganz(ZyklusText.offNote) }
        .listRowBackground(Theme.card)

        Section {
            Toggle(isOn: binding(\.estimates)) { FarbLabel("Periode schätzen", "wand.and.stars", Theme.sleep) }
        } footer: { Text.ganz(ZyklusText.estimateNote) }
        .listRowBackground(Theme.card)

        Section {
            Toggle(isOn: binding(\.onToday)) { FarbLabel("Auf der Übersicht zeigen", "house.fill", Theme.accent) }
        }
        .listRowBackground(Theme.card)

        if model.cycle.needsAccess {
            Section {
                Button(ganz: "Zugriff anfragen") { Task { await model.requestCycleAccess() } }
            } header: { Text("Rechte") } footer: {
                Text.ganz("iOS fragt jede Datenart nur einmal. Später änderst du die Rechte in der Health-App: Profilbild antippen, dann „Apps“ und „Lichtstand“. Verweigerte Leserechte meldet iOS nicht, die Werte fehlen dann einfach.")
            }
            .listRowBackground(Theme.card)
        }
    }

    private func binding(_ path: WritableKeyPath<CycleSettings, Bool>) -> Binding<Bool> {
        Binding(get: { model.data.settings.cycle[keyPath: path] }, set: { value in
            model.update(\.settings, recompute: false) { $0.cycle[keyPath: path] = value }
            model.refreshCycle()
        })
    }

    private func turnOn() {
        isWorking = true
        Task { await model.setCycleOn(true); isWorking = false }
    }
}
