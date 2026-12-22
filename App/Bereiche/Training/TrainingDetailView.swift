import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Alles zu einem Training. Wird in einen vorhandenen NavigationStack geschoben.
struct TrainingDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private let original: Workout
    @State private var effort: Double?
    @State private var maximum: Double?
    @State private var asksDelete = false

    init(workout: Workout) { original = workout; _effort = State(initialValue: workout.effort) }

    private var workout: Workout { model.currentWorkout(original) }

    var body: some View {
        let workout = self.workout, session = model.strengthSession(for: workout)
        return ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                head(workout)
                TrainingKennzahlen(workout: workout, volume: session?.volumeKg)
                if let maximum { TrainingPuls(workout: workout, maximum: maximum) }
                SectionHeader("Anstrengung")
                TrainingAnstrengung(value: effortBinding).glassCard()
                if let session { strength(session) }
                if canDelete(workout) { deleteButton(workout) }
            }
            .padding(Theme.Space.l)
        }
        .trainingScreen()
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            effort = workout.effort ?? session?.effort
            maximum = model.trainingMaxHeartRate(on: workout.start)
        }
    }

    private var effortBinding: Binding<Double?> {
        Binding(get: { effort }, set: { new in
            effort = new
            if let new { model.setTrainingEffort(new, for: workout) }
        })
    }

    private func head(_ workout: Workout) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Label(workout.kind.name, systemImage: workout.kind.symbol).font(.subheadline.weight(.medium)).foregroundStyle(Theme.load)
            Text(workout.title ?? workout.kind.name).font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Text("\(TrainingText.fullDate(workout.start)), \(Format.time(workout.start)) bis \(Format.time(workout.end))").font(.subheadline).foregroundStyle(Theme.textSoft)
            if workout.isManual { Text("Von dir eingetragen").font(.footnote).foregroundStyle(Theme.textFaint) }
        }
    }

    @ViewBuilder private func strength(_ session: StrengthSession) -> some View {
        SectionHeader("Sätze")
        ForEach(session.blocks) { block in
            NavigationLink { UebungDetailView(exerciseID: block.exerciseID) } label: { blockCard(block) }.buttonStyle(.plain)
        }
        if session.blocks.isEmpty { Text("Zu dieser Einheit sind keine Sätze gespeichert.").font(.subheadline).foregroundStyle(Theme.textSoft) }
        if !session.note.isEmpty { Text(session.note).foregroundStyle(Theme.text).glassCard() }
    }

    private func blockCard(_ block: ExerciseBlock) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack { Text(model.exerciseName(block.exerciseID)).font(.headline).foregroundStyle(Theme.text); Spacer(); TrainingPfeil() }
            ForEach(block.sets) { set in
                HStack {
                    Text(set.kind.trainingName).foregroundStyle(Theme.textSoft)
                    Spacer()
                    Text(TrainingText.result(set)).monospacedDigit().foregroundStyle(Theme.text)
                }
                .font(.subheadline).accessibilityElement(children: .combine)
            }
            if !block.note.isEmpty { Text(block.note).font(.footnote).foregroundStyle(Theme.textFaint) }
        }
        .glassCard(interactive: true)
    }

    /// Löschbar ist nur, was in Lichtstand entstanden ist und nicht aus Apple Health kommt.
    private func canDelete(_ workout: Workout) -> Bool { workout.isManual || workout.id == workout.strengthSessionID }

    private func deleteButton(_ workout: Workout) -> some View {
        Button("Training löschen", role: .destructive) { asksDelete = true }
            .foregroundStyle(Theme.attention).frame(maxWidth: .infinity, minHeight: 44)
            .confirmationDialog("Training löschen?", isPresented: $asksDelete, titleVisibility: .visible) {
                Button("Löschen", role: .destructive) {
                    if workout.isManual { model.deleteManualWorkout(workout.id) } else { model.update(\.sessions) { $0.removeAll { $0.id == workout.id } } }
                    dismiss()
                }
            } message: { Text("Deine Belastung wird danach neu berechnet.") }
    }
}

/// Pulszonen wie im Rechenkern: 50, 60, 70, 80, 90 % des Maximalpulses. Index 0 = Zone 1.
enum TrainingZonen {
    static func lower(_ zone: Int, maximum: Double) -> Double { maximum * (0.5 + 0.1 * Double(zone)) }
    static func range(_ zone: Int, maximum: Double) -> String {
        let from = Int(lower(zone, maximum: maximum).rounded(.up))
        return zone == 4 ? "ab \(from)" : "\(from)–\(Int(lower(zone + 1, maximum: maximum).rounded(.up)) - 1)"
    }
    /// Eine Messung gilt bis zur nächsten, höchstens fünf Minuten. Unter Zone 1 zählt nichts.
    static func minutes(_ samples: [Sample], start: Date, end: Date, maximum: Double) -> [Double] {
        var result = [Double](repeating: 0, count: 5)
        for (i, sample) in samples.enumerated() {
            let zone = min(4, Int((sample.value / maximum * 10 + 1e-9).rounded(.down)) - 5)
            guard zone >= 0 else { continue }
            let next = i + 1 < samples.count ? samples[i + 1].date : end
            var seconds = min(max(next.timeIntervalSince(sample.date), 0), 300)
            if i == 0 { let lead = sample.date.timeIntervalSince(start); if lead > 0, lead <= 300 { seconds += lead } }
            result[zone] += seconds / 60
        }
        return result
    }
}

extension AppModel {
    /// Maximalpuls zum Zeitpunkt eines Trainings, nach derselben Regel wie die Belastung.
    func trainingMaxHeartRate(on date: Date) -> Double {
        if let own = data.profile.maxHeartRateOverride, (100...230).contains(own) { return own }
        let age = data.profile.age(on: date).flatMap { $0 >= 0 && $0 < 130 ? $0 : nil } ?? 30
        let estimate = 208 - 0.7 * min(max(age, 10), 100)
        // Der dritthöchste Wert eines Trainings, damit ein einzelner Ausreißer nicht zählt.
        let observed = allWorkouts.filter { DayKey($0.start) <= DayKey(date) && $0.heartRate.count >= 3 }
            .map { $0.heartRate.map(\.value).sorted(by: >)[2] }.filter { $0 <= 225 }.max() ?? 0
        return max(estimate, observed)
    }
}

private struct TrainingKennzahlen: View {
    let workout: Workout, volume: Double?

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), alignment: .topLeading)], alignment: .leading, spacing: Theme.Space.l) {
            StatTile("Dauer", value: Format.duration(workout.minutes))
            if let km = distance { StatTile("Distanz", value: Format.number(km, digits: 2), unit: "km") }
            if let pace { StatTile(pace.label, value: pace.value, unit: pace.unit) }
            if let volume, volume > 0 { StatTile("Volumen", value: Format.number(volume), unit: "kg") }
            if let kcal = workout.energyKcal { StatTile("Aktive Energie", value: Format.number(kcal), unit: "kcal") }
            if let average = workout.averageHeartRate { StatTile("Puls im Mittel", value: Format.number(average), unit: "/min") }
            if let highest = workout.maxHeartRate { StatTile("Höchster Puls", value: Format.number(highest), unit: "/min") }
            if let drop = workout.heartRateRecovery { StatTile("Pulserholung", value: "−\(Format.number(drop))", unit: "in 1 Min.") }
        }
        .glassCard()
    }

    private var distance: Double? { workout.distanceMeters.flatMap { $0 > 0 ? $0 / 1000 : nil } }

    /// Tempo in der Einheit, die für die Sportart üblich ist.
    private var pace: (label: String, value: String, unit: String)? {
        guard let km = distance, workout.minutes > 0 else { return nil }
        func clock(_ minutes: Double) -> String { TrainingText.clock(Int((minutes * 60).rounded())) }
        switch workout.kind {
        case .running, .walking, .hiking: return ("Tempo", clock(workout.minutes / km), "/km")
        case .swimming: return ("Tempo", clock(workout.minutes / (km * 10)), "/100 m")
        case .rowing: return ("Tempo", clock(workout.minutes / (km * 2)), "/500 m")
        case .cycling: return ("Tempo", Format.number(km / (workout.minutes / 60), digits: 1), "km/h")
        default: return nil
        }
    }
}

/// Pulsverlauf über den Zonen und Minuten je Zone.
private struct TrainingPuls: View {
    let workout: Workout, maximum: Double
    private struct Band: Identifiable { let id: Int, low: Double, high: Double }

    var body: some View {
        SectionHeader("Puls")
        if workout.heartRate.count > 1 { chart.glassCard(); zones.glassCard() } else {
            EmptyNote(symbol: "heart.slash", title: "Kein Pulsverlauf", text: "Für dieses Training gibt es keine Pulsmessung. Deine Anstrengung unten ersetzt sie in der Belastung.")
        }
    }

    /// Höchstens rund 180 Punkte, jeweils gemittelt.
    private var samples: [Sample] {
        let all = workout.heartRate, size = max(1, all.count / 180)
        return stride(from: 0, to: all.count, by: size).map { i in
            let part = all[i..<min(i + size, all.count)]
            return Sample(part[part.startIndex].date, part.map(\.value).reduce(0, +) / Double(part.count))
        }
    }

    private var chart: some View {
        let samples = self.samples
        let low = max(30, (samples.map(\.value).min() ?? 60) - 8), high = (samples.map(\.value).max() ?? 180) + 8
        let bands = (0..<5).compactMap { zone -> Band? in
            let from = max(low, zone == 0 ? 0 : TrainingZonen.lower(zone, maximum: maximum)), to = min(high, zone == 4 ? .infinity : TrainingZonen.lower(zone + 1, maximum: maximum))
            return to > from ? Band(id: zone, low: from, high: to) : nil
        }
        return Chart {
            ForEach(bands) { band in
                RectangleMark(xStart: .value("Beginn", workout.start), xEnd: .value("Ende", workout.end), yStart: .value("Von", band.low), yEnd: .value("Bis", band.high))
                    .foregroundStyle(Theme.zone(band.id).opacity(0.16))
            }
            ForEach(samples, id: \.date) { sample in
                LineMark(x: .value("Zeit", sample.date), y: .value("Puls", sample.value)).foregroundStyle(Theme.text).lineStyle(StrokeStyle(lineWidth: 1.8))
            }
        }
        .chartYScale(domain: low...high)
        .chartXScale(domain: workout.start...max(workout.end, workout.start.addingTimeInterval(60)))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { (_: AxisValue) in
                AxisValueLabel(format: Date.FormatStyle(locale: TrainingText.german).hour(.twoDigits(amPM: .omitted)).minute()).foregroundStyle(Theme.textFaint)
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { (_: AxisValue) in AxisGridLine().foregroundStyle(Theme.line); AxisValueLabel().foregroundStyle(Theme.textFaint) }
        }
        .frame(height: 200)
        .accessibilityLabel("Pulsverlauf")
        .accessibilityValue("Im Mittel \(Int(workout.averageHeartRate ?? 0)), höchstens \(Int(workout.maxHeartRate ?? 0)) Schläge pro Minute")
    }

    private var zones: some View {
        let minutes = TrainingZonen.minutes(workout.heartRate, start: workout.start, end: workout.end, maximum: maximum), longest = max(minutes.max() ?? 0, 1)
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            ForEach((0..<5).reversed(), id: \.self) { zone in
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    HStack {
                        Text("Zone \(zone + 1)").foregroundStyle(Theme.text)
                        Text(TrainingZonen.range(zone, maximum: maximum)).font(.footnote).foregroundStyle(Theme.textFaint)
                        Spacer()
                        Text(Format.duration(minutes[zone])).monospacedDigit().foregroundStyle(Theme.text)
                    }
                    .font(.subheadline)
                    LevelBar(value: minutes[zone] / longest, color: Theme.zone(zone))
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
