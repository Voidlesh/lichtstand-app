import LichtstandKit
import LichtstandUI
import SwiftUI

private enum EssenSuchStand {
    case idle, loading, done([Food]), failed(String)
}

private struct EssenAnfrage: Equatable {
    var text: String
    var id = UUID()
}

/// Essen suchen, scannen oder anlegen. Wird als Sheet gezeigt.
struct EssenEintragenView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let day: DayKey
    @State private var slot: MealSlot
    @State private var query = ""
    @State private var request: EssenAnfrage?
    @State private var online = EssenSuchStand.idle
    @State private var picked: Food?
    @State private var scanned: Food?
    @State private var showScanner = false
    @State private var showOwn = false
    @State private var hint: TagebuchHinweis?

    init(slot: MealSlot, day: DayKey) {
        self.day = day
        _slot = State(initialValue: slot)
    }

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    actions
                    localSections
                    if !trimmed.isEmpty { onlineSection }
                    Section {
                        Text("Onlinesuche und Barcodes: Open Food Facts (Open Database License).")
                            .font(.footnote)
                            .foregroundStyle(Theme.textFaint)
                    }
                }
                .listRowBackground(Theme.card)
            }
            .lichtForm()
            .navigationTitle("Essen eintragen")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Lebensmittel suchen")
            .onSubmit(of: .search) { searchOnline() }
            .onChange(of: query) {
                request = nil
                online = .idle
            }
            .task(id: request) { await runSearch() }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .navigationDestination(item: $picked) { food in
                EssenMengeView(food: food, slot: $slot) { grams in add(food, grams: grams) }
            }
            .sheet(isPresented: $showScanner, onDismiss: {
                picked = scanned
                scanned = nil
            }) {
                EssenBarcodeView { food in
                    scanned = food
                    showScanner = false
                }
            }
            .sheet(isPresented: $showOwn, onDismiss: {
                picked = scanned
                scanned = nil
            }) {
                EssenEigenesView(name: trimmed) { food in
                    scanned = food
                    showOwn = false
                }
            }
        }
        .tagebuchHinweis($hint)
    }

    private var actions: some View {
        Section {
            MenueFeld(title: "Mahlzeit", selection: $slot, options: MealSlot.allCases.map { ($0, $0.name) })
            Button("Barcode scannen", systemImage: "barcode.viewfinder") { showScanner = true }
            Button("Eigenes Lebensmittel anlegen", systemImage: "square.and.pencil") { showOwn = true }
        } footer: {
            Text("Eintrag für \(TagebuchDatum.inSentence(day))")
        }
    }

    /// Eigene und zuletzt benutzte zuerst, dann die Grundliste, ohne Doppelte.
    private var basics: [Food] {
        let own = Set(model.data.foods.map(\.id))
        return BasicFoods.all.filter { !own.contains($0.id) }
    }

    private func matches(_ food: Food) -> Bool {
        food.name.localizedStandardContains(trimmed) || (food.brand?.localizedStandardContains(trimmed) ?? false)
    }

    @ViewBuilder private var localSections: some View {
        if trimmed.isEmpty {
            if !model.data.foods.isEmpty {
                Section("Zuletzt benutzt") { rows(Array(model.data.foods.prefix(15))) }
            }
            Section("Grundlebensmittel") { rows(basics) }
        } else {
            let found = Array((model.data.foods.filter(matches) + basics.filter(matches)).prefix(30))
            Section("Auf dem Gerät") {
                if found.isEmpty {
                    Text("Nichts Passendes gespeichert.").foregroundStyle(Theme.textSoft)
                } else {
                    rows(found)
                }
            }
        }
    }

    private var onlineSection: some View {
        Section("Online") {
            switch online {
            case .idle:
                Button("Online suchen", systemImage: "globe") { searchOnline() }
            case .loading:
                HStack(spacing: Theme.Space.m) {
                    ProgressView()
                    Text("Suche läuft").foregroundStyle(Theme.textSoft)
                }
            case .done(let foods):
                if foods.isEmpty {
                    Text("Nichts gefunden. Versuch einen anderen Begriff oder lege das Lebensmittel selbst an.").foregroundStyle(Theme.textSoft)
                } else {
                    rows(foods)
                }
            case .failed(let message):
                Text("Suche fehlgeschlagen: \(message)").foregroundStyle(Theme.textSoft)
                Button("Erneut versuchen", systemImage: "arrow.clockwise") { searchOnline() }
            }
        }
    }

    private func rows(_ foods: [Food]) -> some View {
        ForEach(foods) { food in
            Button {
                picked = food
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(food.name).foregroundStyle(Theme.text)
                    Text(subtitle(food)).font(.footnote).foregroundStyle(Theme.textSoft)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .formularZeile()
        }
    }

    private func subtitle(_ food: Food) -> String {
        let energy = "\(Format.number(food.per100g.kcal)) kcal je 100 g"
        guard let brand = food.brand, !brand.isEmpty else { return energy }
        return "\(brand) · \(energy)"
    }

    private func searchOnline() {
        guard !trimmed.isEmpty else { return }
        request = EssenAnfrage(text: trimmed)
    }

    /// Wartet kurz, damit mehrfaches Auslösen nur eine Anfrage ergibt.
    private func runSearch() async {
        guard let request else { return }
        online = .loading
        do {
            try await Task.sleep(for: .milliseconds(500))
            let foods = try await FoodSearch.online(request.text)
            guard !Task.isCancelled else { return }
            online = .done(foods)
        } catch {
            guard !Task.isCancelled else { return }
            online = .failed(error.localizedDescription)
        }
    }

    private func add(_ food: Food, grams: Double) {
        let date = TagebuchDatum.moment(on: day, hour: TagebuchDatum.hour(for: slot))
        model.addMeal(MealEntry(date: date, slot: slot, food: food, grams: grams))
        picked = nil
        hint = TagebuchHinweis(text: "\(food.name) eingetragen")
    }
}
