import LichtstandKit
import LichtstandUI
import SwiftUI

/// Angaben zur Person. Änderungen gelten beim Verlassen der Seite.
struct ProfilView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var draft = UserProfile()
    @State private var isLoaded = false

    var body: some View {
        Form {
            if model.data.settings.demoMode {
                Section { Text("Im Demo-Modus gehört dieses Profil zu den Beispieldaten und lässt sich nicht ändern. Schalte den Demo-Modus in den Einstellungen aus, um dein eigenes einzutragen.").foregroundStyle(Theme.textSoft) }
                    .listRowBackground(Theme.card)
            }
            if isLoaded { fields.disabled(model.data.settings.demoMode) }
        }
        .lichtForm()
        .navigationTitle("Profil").navigationBarTitleDisplayMode(.inline)
        .onAppear { if !isLoaded { draft = model.data.profile; isLoaded = true } }
        .onDisappear(perform: save)
        .onChange(of: scenePhase) { _, phase in if phase != .active { save() } }
    }

    @ViewBuilder private var fields: some View {
        Section {
            HStack {
                Text("Name").foregroundStyle(Theme.text)
                TextField("Optional", text: $draft.name).multilineTextAlignment(.trailing).textContentType(.givenName).submitLabel(.done)
            }
            GeburtsdatumFeld(date: $draft.birthDate)
            GeschlechtFeld(sex: $draft.sex)
            ZahlFeld(title: "Größe", unit: "cm", range: 100...230, value: $draft.heightCm)
        } footer: {
            Text("Alter und Geschlecht bestimmen Maximalpuls, Schlafbedarf und die Vergleichswerte des biologischen Alters. Die Größe hilft beim Kalorienziel.")
        }
        .listRowBackground(Theme.card)

        Section {
            Toggle("Maximalpuls automatisch", isOn: automaticPulse)
            if let own = draft.maxHeartRateOverride {
                Stepper(value: Binding(get: { own }, set: { draft.maxHeartRateOverride = $0 }), in: 120...230, step: 1) {
                    Text("\(Format.number(own)) S/min").monospacedDigit()
                }
            } else {
                LabeledContent("Geschätzt", value: "\(Format.number(estimatedPulse)) S/min")
            }
        } footer: {
            Text("Automatisch gilt die Formel 208 minus 0,7 mal Alter\(draft.birthDate == nil ? ", ohne Geburtsdatum mit 30 Jahren" : ""). S/min steht für Schläge pro Minute. Kennst du deinen gemessenen Maximalpuls, trage ihn ein. Er bestimmt deine Pulszonen.")
        }
        .listRowBackground(Theme.card)

        Section {
            Toggle("Schlafbedarf automatisch", isOn: automaticSleep)
            if let own = draft.sleepNeedOverride {
                Stepper(value: Binding(get: { own }, set: { draft.sleepNeedOverride = $0 }), in: 300...660, step: 15) {
                    Text(Format.duration(own)).monospacedDigit()
                }
            }
        } footer: {
            Text("Automatisch geht Lichtstand von der Empfehlung für dein Alter aus und passt sie an deine längeren Nächte an. Zuschläge für Belastung und Schlafschuld kommen in beiden Fällen dazu.")
        }
        .listRowBackground(Theme.card)
    }

    private var estimatedPulse: Double { HeartZones.estimatedMaximum(age: draft.age()) }

    private var automaticPulse: Binding<Bool> {
        Binding(get: { draft.maxHeartRateOverride == nil }, set: { draft.maxHeartRateOverride = $0 ? nil : estimatedPulse.rounded() })
    }
    private var automaticSleep: Binding<Bool> {
        Binding(get: { draft.sleepNeedOverride == nil }, set: { draft.sleepNeedOverride = $0 ? nil : 480 })
    }

    /// Schreibt nur die Felder dieser Seite zurück, die Ernährungsziele gehören zum Tagebuch.
    private func save() {
        guard isLoaded, !model.data.settings.demoMode else { return }
        var changed = model.data.profile
        changed.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        changed.birthDate = draft.birthDate; changed.sex = draft.sex; changed.heightCm = draft.heightCm
        changed.maxHeartRateOverride = draft.maxHeartRateOverride; changed.sleepNeedOverride = draft.sleepNeedOverride
        guard changed != model.data.profile else { return }
        model.update(\.profile) { $0 = changed }
    }
}
