import LichtstandKit
import LichtstandUI
import SwiftUI

/// Übliche Getränke mit ihrem Koffein. Schwarzer Tee (220 ml) und Filterkaffee (200 ml) nach der Europäischen Behörde für Lebensmittelsicherheit.
struct TagebuchKoffein: Identifiable {
    let name: String, mg: Double, symbol: String
    var id: String { name }

    static let all = [
        TagebuchKoffein(name: "Espresso", mg: 60, symbol: "cup.and.saucer"),
        TagebuchKoffein(name: "Filterkaffee", mg: 90, symbol: "mug"),
        TagebuchKoffein(name: "Schwarzer Tee", mg: 50, symbol: "leaf"),
        TagebuchKoffein(name: "Energydrink", mg: 80, symbol: "bolt")
    ]
}

private enum TrinkBlatt: String, Identifiable {
    case water, caffeine
    var id: String { rawValue }
}

/// Wasser und Koffein eines Tages mit Fortschritt und Schnellwahl.
struct TagebuchTrinken: View {
    @Environment(AppModel.self) private var model
    let day: DayKey
    @Binding var hint: TagebuchHinweis?
    @State private var sheet: TrinkBlatt?
    @ScaledMetric(relativeTo: .body) private var symbolWidth = 28.0

    /// Orientierungswert für Erwachsene, kein persönliches Ziel.
    private let caffeineReference = 400.0

    private var water: Double { model.record(day)?.waterMl ?? model.report(day)?.nutrition?.waterMl ?? 0 }
    private var waterGoal: Double { model.data.profile.waterGoalMl }
    private var caffeine: Double { model.record(day)?.caffeineMg ?? model.report(day)?.nutrition?.caffeineMg ?? 0 }

    var body: some View {
        VStack(spacing: Theme.Space.m) {
            row(symbol: "drop.fill", title: "Wasser",
                value: "\(Format.number(water)) von \(Format.number(waterGoal)) ml",
                progress: waterGoal > 0 ? water / waterGoal : 0, color: Theme.sleep) {
                Button("+150 ml") { addWater(150) }
                Button("+250 ml") { addWater(250) }
                Button("+500 ml") { addWater(500) }
                Button("Andere Menge", systemImage: "slider.horizontal.3") { sheet = .water }
                if water > 0 { Divider(); Button("Letztes Wasser löschen", systemImage: "arrow.uturn.backward", role: .destructive) { removeLast(.water) } }
            }
            Divider().overlay(Theme.line)
            row(symbol: "cup.and.saucer.fill", title: "Koffein",
                value: "\(Format.number(caffeine)) mg, Orientierung \(Format.number(caffeineReference)) mg",
                progress: caffeine / caffeineReference, color: Theme.load) {
                ForEach(TagebuchKoffein.all) { drink in
                    Button("\(drink.name) \(Format.number(drink.mg)) mg") { addCaffeine(drink.mg) }
                }
                Button("Andere Menge", systemImage: "slider.horizontal.3") { sheet = .caffeine }
                if caffeine > 0 { Divider(); Button("Letztes Koffein löschen", systemImage: "arrow.uturn.backward", role: .destructive) { removeLast(.caffeine) } }
            }
        }
        .glassCard()
        .sheet(item: $sheet) { item in
            switch item {
            case .water: SchnellMengeView.water { addWater($0) }
            case .caffeine: SchnellMengeView.caffeine { addCaffeine($0) }
            }
        }
    }

    private func row<Actions: View>(symbol: String, title: String, value: String, progress: Double, color: Color,
                                    @ViewBuilder actions: () -> Actions) -> some View {
        let buttons = actions()
        return HStack(spacing: Theme.Space.m) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: symbolWidth).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).foregroundStyle(Theme.text)
                Text(value).font(.footnote.monospacedDigit()).foregroundStyle(Theme.textSoft)
                LevelBar(value: progress, color: color)
            }
            .accessibilityElement(children: .combine)
            Menu {
                buttons
            } label: {
                Image(systemName: "plus").frame(width: 30, height: 30)
            }
            .buttonStyle(.glass)
            .accessibilityLabel("\(title) hinzufügen")
        }
        .frame(minHeight: 44)
    }

    private func addWater(_ ml: Double) {
        let date = TagebuchDatum.moment(on: day)
        Task {
            await model.addWater(ml, at: date)
            report("\(Format.number(ml)) ml Wasser eingetragen")
        }
    }

    private func addCaffeine(_ mg: Double) {
        let date = TagebuchDatum.moment(on: day)
        Task {
            await model.addCaffeine(mg, at: date)
            report("\(Format.number(mg)) mg Koffein eingetragen")
        }
    }

    private func removeLast(_ drink: Drink) {
        Task {
            let amount = await model.removeLast(drink, on: day)
            report("\(Format.number(amount ?? 0)) \(drink == .water ? "ml" : "mg") \(drink.title) gelöscht")
        }
    }

    private func report(_ success: String) {
        if let message = model.takeNotice() { hint = TagebuchHinweis(text: message, isError: true) }
        else { hint = TagebuchHinweis(text: success) }
    }
}

/// Gewicht des gewählten Tages mit der Möglichkeit, es nachzutragen.
struct TagebuchGewicht: View {
    @Environment(AppModel.self) private var model
    let day: DayKey
    @Binding var hint: TagebuchHinweis?
    @State private var showEntry = false
    @ScaledMetric(relativeTo: .body) private var symbolWidth = 28.0

    private var value: String { model.record(day)?.weightKg.map { "\(Format.number($0, digits: 1)) kg" } ?? "–" }

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            Image(systemName: "scalemass").foregroundStyle(Theme.recovery).frame(width: symbolWidth).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Gewicht").foregroundStyle(Theme.text)
                Text(value).font(.footnote.monospacedDigit()).foregroundStyle(Theme.textSoft)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button { showEntry = true } label: { Image(systemName: "plus").frame(width: 30, height: 30) }
                .buttonStyle(.glass)
                .accessibilityLabel("Gewicht eintragen")
        }
        .frame(minHeight: 44)
        .glassCard()
        .sheet(isPresented: $showEntry) { SchnellGewichtView(day: day) { add($0) } }
    }

    private func add(_ kg: Double) {
        let date = TagebuchDatum.moment(on: day, hour: 8)
        Task {
            await model.addWeight(kg, at: date)
            if let message = model.takeNotice() { hint = TagebuchHinweis(text: message, isError: true) }
            else { hint = TagebuchHinweis(text: "\(Format.number(kg, digits: 1)) kg eingetragen") }
        }
    }
}
