import LichtstandKit
import LichtstandUI
import SwiftUI

/// Schalter „Für KI freigeben“ für jeden eigenen Eintrag. Geschützte stehen ohne Schalter da.
struct FreigabeSchalter: View {
    @Environment(AppModel.self) private var model

    static let note = "Nur freigegebene Einträge kann ein Sprachmodell lesen, auch das auf deinem iPhone. Sonst weiß es nicht, dass es sie gibt."
    static let never = "Solche Einträge gibt Lichtstand nie weiter."

    var body: some View {
        ForEach(model.data.tags.filter(\.isCustom)) { tag in
            if PrivateWords.hide(tag) {
                VStack(alignment: .leading, spacing: 2) {
                    Text.ganz(tag.name).foregroundStyle(Theme.text)
                    Text.ganz(Self.never).font(.footnote).foregroundStyle(Theme.textSoft)
                }
                .fixedSize(horizontal: false, vertical: true).accessibilityElement(children: .combine)
            } else {
                Toggle(isOn: Binding(get: { tag.isShared }, set: { share(tag.id, $0) })) { Text.ganz(tag.name).fixedSize(horizontal: false, vertical: true) }
                    .accessibilityLabel("\(tag.name) für KI freigeben")
            }
        }
    }

    private func share(_ id: String, _ isOn: Bool) {
        model.update(\.tags, recompute: false) { list in
            if let index = list.firstIndex(where: { $0.id == id }) { list[index].isShared = isOn }
        }
    }
}

/// Nur diese Freigabe, erreichbar aus den Freigaben der eigenen KI. Die Seite „Einträge verwalten“ blendet mit ähnlichen Schaltern bloß ein und aus.
struct TagebuchFreigabeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showsNew = false

    private var hasOwn: Bool { model.data.tags.contains(where: \.isCustom) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if hasOwn { FreigabeSchalter() } else {
                        Text.ganz("Du hast noch keine eigenen Einträge.").foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
                    }
                    Button("Eigenen Eintrag anlegen", systemImage: "plus") { showsNew = true }.formularZeile()
                } header: { Text.ganz("Deine eigenen Einträge") } footer: { Text.ganz(FreigabeSchalter.note) }
                .listRowBackground(Theme.card)
                Section {
                    paragraph("Geht immer mit", "Mitgelieferte Einträge wie „Schmerzen“, „Krank gefühlt“ oder „Alkohol“ gehören immer zum Bereich Journal. Das gilt auch, wenn du sie im Journal ausgeblendet hast.")
                    paragraph("Geht nie mit", "Eigene Einträge, die hier aus sind. Und solche, an deren Namen Lichtstand Zyklus, Blutwerte, Blutdruck, Blutzucker oder den Wecker erkennt.")
                } header: { Text.ganz("Was zum Bereich Journal gehört") }
                .listRowBackground(Theme.card)
            }
            .unterLeisteAusblenden().lichtForm(Theme.sleep).umbruchwache()
            .navigationTitle("Für KI freigeben").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .sheet(isPresented: $showsNew) { TagebuchNeuView() }
        }
    }

    private func paragraph(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text.ganz(title).font(.headline).foregroundStyle(Theme.text)
            Text.ganz(text).font(.subheadline).foregroundStyle(Theme.text)
        }
        .fixedSize(horizontal: false, vertical: true).accessibilityElement(children: .combine)
    }
}
