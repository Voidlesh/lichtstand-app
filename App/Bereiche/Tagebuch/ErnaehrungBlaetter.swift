import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

extension AppModel {
    /// Ändert die Menge einer Mahlzeit und gleicht den Eintrag in Apple Health an.
    func changeGrams(of meal: MealEntry, to grams: Double) {
        var changed = meal
        changed.grams = grams
        update(\.meals) { list in
            if let index = list.firstIndex(where: { $0.id == meal.id }) { list[index] = changed }
        }
        guard !data.settings.demoMode else { return }
        Task {
            do {
                try await health.deleteMeal(meal.id)
                try await health.saveMeal(changed)
            } catch {
                notice = "Die Menge ist gespeichert, aber nicht in Apple Health: \(error.localizedDescription)"
            }
        }
    }
}

struct ErnaehrungMengeAendern: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let meal: MealEntry
    @State private var text = ""

    private var grams: Double? { TagebuchZahl.parse(text).flatMap { $0 > 0 && $0 <= 5000 ? $0 : nil } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TagebuchZahlFeld(title: "Menge", unit: "g", text: $text)
                    if let grams {
                        Text("\(Format.number((meal.food.per100g * (grams / 100)).kcal)) kcal").foregroundStyle(Theme.textSoft)
                    } else {
                        Text("Gib eine Menge zwischen 1 und 5.000 g ein.").foregroundStyle(Theme.textSoft)
                    }
                }
                .listRowBackground(Theme.card)
                Section {
                    Button("Eintrag löschen", systemImage: "trash", role: .destructive) {
                        model.deleteMeal(meal)
                        dismiss()
                    }
                }
                .listRowBackground(Theme.card)
            }
            .lichtForm()
            .navigationTitle(meal.food.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        if let grams { model.changeGrams(of: meal, to: grams) }
                        dismiss()
                    }
                    .disabled(grams == nil)
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear { text = TagebuchZahl.input(meal.grams) }
    }
}

struct ErnaehrungZieleSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var protein = 1.6
    @State private var automatic = true
    @State private var kcal = 2200.0
    @State private var water = 2500.0

    var body: some View {
        NavigationStack {
            Form {
                Section("Protein") {
                    Stepper("\(Format.number(protein, digits: 1)) g je kg Körpergewicht", value: $protein, in: 0.8...3.0, step: 0.1)
                }
                .listRowBackground(Theme.card)
                Section {
                    Toggle("Automatisch aus dem Verbrauch", isOn: $automatic)
                    if !automatic {
                        Stepper("\(Format.number(kcal)) kcal", value: $kcal, in: 1200...6000, step: 50)
                    }
                } header: {
                    Text("Kalorien")
                }
                .listRowBackground(Theme.card)
                Section("Wasser") {
                    Stepper("\(Format.number(water)) ml am Tag", value: $water, in: 1000...6000, step: 250)
                }
                .listRowBackground(Theme.card)
            }
            .lichtForm()
            .navigationTitle("Ziele")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Speichern") { save() } }
            }
        }
        .onAppear { load() }
    }

    private func load() {
        let profile = model.data.profile
        protein = profile.proteinPerKg
        automatic = profile.kcalGoal == nil
        if let fixed = profile.kcalGoal {
            kcal = fixed
        } else if let current = model.report(model.selectedDay)?.nutrition?.goal.kcal, current >= 1200 {
            kcal = (current / 50).rounded() * 50
        }
        water = profile.waterGoalMl
    }

    private func save() {
        model.update(\.profile) { profile in
            profile.proteinPerKg = protein
            profile.kcalGoal = automatic ? nil : kcal
            profile.waterGoalMl = water
        }
        dismiss()
    }
}

/// Koffein im Körper über den Tag, mit der empfohlenen Zubettgehzeit.
struct ErnaehrungKoffein: View {
    @Environment(AppModel.self) private var model
    let day: DayKey
    /// Platz über dem Diagramm für die Beschriftung der Bettzeit.
    @ScaledMetric(relativeTo: .caption) private var labelSpace: CGFloat = 20

    private var curve: [Sample] { model.report(day)?.nutrition?.caffeineCurve ?? [] }
    private var bedtime: Date? { model.report(day)?.sleep?.tonight.bedtime }

    /// Wert der Kurve beim Zubettgehen, falls sie so weit reicht.
    private var atBedtime: Double? {
        guard let bedtime, let last = curve.last, bedtime <= last.date.addingTimeInterval(1800) else { return nil }
        return curve.min { abs($0.date.timeIntervalSince(bedtime)) < abs($1.date.timeIntervalSince(bedtime)) }?.value
    }

    var body: some View {
        SectionHeader("Koffein im Körper")
        if curve.contains(where: { $0.value >= 1 }) {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                chart.frame(height: 180).padding(.top, bedtime == nil ? 0 : labelSpace)
                Text(caption).font(.footnote).foregroundStyle(Theme.textSoft)
            }
            .glassCard()
        } else {
            EmptyNote(symbol: "cup.and.saucer", title: "Kein Koffein erfasst",
                      text: "Trag Kaffee oder Tee ein, dann siehst du, wie viel noch wirkt.")
        }
    }

    private var caption: String {
        var parts = ["Schätzung mit 5 Stunden Halbwertszeit."]
        if let bedtime {
            parts.append("Zubettgehen um \(Format.time(bedtime)) Uhr" + (atBedtime.map { ", dann noch etwa \(Format.number($0)) mg." } ?? "."))
        }
        return parts.joined(separator: " ")
    }

    private var chart: some View {
        Chart {
            ForEach(curve, id: \.date) { sample in
                AreaMark(x: .value("Zeit", sample.date), y: .value("Koffein in mg", sample.value))
                    .foregroundStyle(Theme.load.opacity(0.25))
                LineMark(x: .value("Zeit", sample.date), y: .value("Koffein in mg", sample.value))
                    .foregroundStyle(Theme.load)
            }
            if let bedtime {
                RuleMark(x: .value("Zubettgehen", bedtime))
                    .foregroundStyle(Theme.sleep)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        HStack(spacing: Theme.Space.xs) {
                            Image(systemName: "bed.double.fill")
                            Text("Bett \(Format.time(bedtime))")
                        }
                        .font(.caption)
                        .foregroundStyle(Theme.sleep)
                        .fixedSize()
                    }
            }
        }
        .accessibilityLabel("Verlauf des Koffeins im Körper. \(caption)")
    }
}
