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
                try await health.deleteMeals([meal.id])
                if try await health.saveMeal(changed) { noteMealInHealth(meal.id) }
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

    private var grams: Double? { TagebuchZahl.grams(text) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TagebuchZahlFeld(title: "Menge", unit: "g", text: $text)
                    if let grams {
                        Text.ganz("\(Format.number((meal.food.per100g * (grams / 100)).kcal)) kcal").foregroundStyle(Theme.textSoft)
                    } else {
                        Text.ganz("Gib eine Menge bis höchstens 5.000 g ein.").foregroundStyle(Theme.textSoft)
                    }
                } header: {
                    Text.ganz(meal.food.name)
                }
                .listRowBackground(Theme.card)
                Section {
                    Button(ganz: "Eintrag löschen", systemImage: "trash", role: .destructive) {
                        model.deleteMeal(meal)
                        dismiss()
                    }
                    .foregroundStyle(Theme.alert).tint(Theme.alert)
                }
                .listRowBackground(Theme.card)
            }
            .lichtForm(Theme.food)
            .navigationTitle("Menge ändern")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        if let grams { model.changeGrams(of: meal, to: grams) }
                        dismiss()
                    }
                    .disabled(grams == nil)
                }
            }
        }
        .blattHoehe([.medium])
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
    @State private var hasWeightGoal = false
    @State private var weight = ""

    private var weightGoal: Double? { TagebuchZahl.parse(weight).flatMap { $0 >= 20 && $0 <= 350 ? $0 : nil } }
    /// Letztes bekanntes Gewicht bis heute.
    private var current: Double? { model.records.values.filter { $0.weightKg != nil }.max { $0.day < $1.day }?.weightKg }

    var body: some View {
        NavigationStack {
            Form {
                Section("Protein") {
                    Stepper(value: $protein, in: 0.8...3.0, step: 0.1) { Text.ganz("\(Format.number(protein, digits: 1)) g je kg Körpergewicht") }
                }
                .listRowBackground(Theme.card)
                Section {
                    Toggle(ganz: "Automatisch aus dem Verbrauch", isOn: $automatic)
                    if !automatic {
                        Stepper(value: $kcal, in: 1200...6000, step: 50) { Text.ganz("\(Format.number(kcal)) kcal") }
                    }
                } header: {
                    Text("Kalorien")
                }
                .listRowBackground(Theme.card)
                weightSection
                Section("Wasser") {
                    Stepper(value: $water, in: 1000...6000, step: 250) { Text.ganz("\(Format.number(water)) ml am Tag") }
                }
                .listRowBackground(Theme.card)
            }
            .lichtForm(Theme.food)
            .navigationTitle("Ziele")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Sichern") { save() }.disabled(hasWeightGoal && weightGoal == nil) }
            }
        }
        .onAppear { load() }
    }

    private var weightSection: some View {
        Section {
            Toggle(ganz: "Gewichtsziel", isOn: $hasWeightGoal)
            if hasWeightGoal { TagebuchZahlFeld(title: "Zielgewicht", unit: "kg", text: $weight) }
        } header: {
            Text("Gewicht")
        } footer: {
            Text.ganz(weightNote)
        }
        .listRowBackground(Theme.card)
    }

    private var weightNote: String {
        guard hasWeightGoal else {
            if model.data.profile.weightGoalKg != nil { return "Beim Sichern wird dein Gewichtsziel gelöscht." }
            return "Mit einem Ziel passt Lichtstand das automatische Kalorienziel an."
        }
        guard weightGoal != nil else { return "Gib ein Ziel zwischen 20 und 350 kg ein." }
        let now = current.map { "Zuletzt gewogen: \(Format.number($0, digits: 1)) kg. " } ?? "Es wirkt erst, wenn dein Gewicht bekannt ist. "
        guard automatic else { return now + "Du hast ein festes Kalorienziel. Das Gewichtsziel ändert es nicht." }
        return now + "Liegt das Ziel mehr als 1 kg unter deinem Gewicht, zieht Lichtstand 300 kcal vom automatischen Kalorienziel ab, aber nie unter 1.400 kcal. Liegt es mehr als 1 kg darüber, kommen 250 kcal dazu."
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
        hasWeightGoal = profile.weightGoalKg != nil
        if let start = profile.weightGoalKg ?? current { weight = TagebuchZahl.input(start) }
    }

    private func save() {
        model.update(\.profile) { profile in
            profile.proteinPerKg = protein
            profile.kcalGoal = automatic ? nil : kcal
            profile.waterGoalMl = water
            profile.weightGoalKg = hasWeightGoal ? weightGoal : nil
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
                Text.ganz(caption).font(.footnote).foregroundStyle(Theme.textSoft)
            }
            .glassCard()
        } else {
            EmptyNote(symbol: "cup.and.saucer", title: "Kein Koffein erfasst",
                      text: "Trag Kaffee, Tee oder eine eigene Menge ein, dann siehst du, wie viel noch wirkt.")
        }
    }

    /// Mitternacht oder eine halbe Stunde nach einer späteren Bettzeit, damit ihre Linie im Bild bleibt.
    private var end: Date { max(day.adding(1).start(), bedtime?.addingTimeInterval(1800) ?? .distantPast) }
    /// Obere Beschriftung der Achse in Schritten von 50 mg.
    private var top: Double { max(50, ((curve.map(\.value).max() ?? 0) / 50).rounded(.up) * 50) }

    private var caption: String {
        var parts = ["Schätzung mit 5 Stunden Halbwertszeit."]
        if let bedtime {
            parts.append("Zubettgehen um \(Format.clock(bedtime))" + (atBedtime.map { ", dann noch etwa \(Format.number($0)) mg." } ?? "."))
        }
        return parts.joined(separator: " ")
    }

    private var chart: some View {
        Chart {
            ForEach(curve, id: \.date) { sample in
                AreaMark(x: .value("Zeit", sample.date), y: .value("Koffein in mg", sample.value))
                    .foregroundStyle(Theme.goldEdge.opacity(0.25))
                LineMark(x: .value("Zeit", sample.date), y: .value("Koffein in mg", sample.value))
                    .foregroundStyle(Theme.goldEdge)
            }
            if let bedtime {
                RuleMark(x: .value("Zubettgehen", bedtime))
                    .foregroundStyle(Theme.sleep)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    // Nur über der Zeichenfläche: Weiter rechts klebte sie an der Zahl der Achse.
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .plot), y: .disabled)) {
                        HStack(spacing: Theme.Space.xs) {
                            Image(systemName: "bed.double.fill")
                            Text.ganz("Bett \(Format.clock(bedtime))")
                        }
                        .font(.caption)
                        .foregroundStyle(Theme.sleep)
                        .fixedSize()
                    }
            }
        }
        .chartYScale(domain: 0...top)
        .hourAxis(day.start()...end)
        .valueAxis(Array(stride(from: 0.0, through: top, by: top / 2))) { "\(Format.number($0)) mg" }
        .accessibilityLabel("Verlauf des Koffeins im Körper. \(caption)")
    }
}
