import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

struct BelastungView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let workouts = model.record(model.selectedDay)?.workouts ?? []
        DetailPage(title: "Belastung", glow: Theme.load) {
            if let load = model.selected?.load {
                DetailHero(label: "Belastung", value: load.score, color: Theme.load, headline: load.headline, standing: load.standing,
                           target: load.target.range)
                Text(load.isLimitOnly ? "Obergrenze: \(Format.number(load.targetHigh))" : "Zielbereich: \(Format.number(load.targetLow)) bis \(Format.number(load.targetHigh))")
                    .font(.subheadline).foregroundStyle(Theme.textSoft)
                LoadCurve(load: load, day: model.selectedDay)
                ShareSection(load: load)
                ZoneSection(minutes: load.zoneMinutes, workouts: workouts)
            } else {
                EmptyNote(symbol: "flame", title: "Keine Belastung berechnet", text: "Dafür braucht Lichtstand Puls, Schritte oder ein Training von diesem Tag.")
            }
            workoutSection(workouts)
            TwoWeekSection(title: "14 Tage", color: Theme.load, metric: .load) { $0.load?.score }
            MeaningSection(
                "Der Wert wächst über den Tag. Er zählt, was dein Herz, deine Muskeln und dein Alltag dir abverlangen.",
                "Je höher er steht, desto mehr Anstrengung braucht jeder weitere Punkt. 100 erreichst du nur an außergewöhnlichen Tagen.",
                "Der Zielbereich richtet sich nach deiner Erholung und nach dem, was du zuletzt gewohnt warst. Bei niedriger Erholung oder mehreren auffälligen Nachtwerten gibt es nur eine Obergrenze.")
        }
    }

    private func workoutSection(_ workouts: [Workout]) -> some View {
        CardSection(title: "Trainings") {
            if workouts.isEmpty {
                Text("An diesem Tag ist kein Training aufgezeichnet.").font(.subheadline).foregroundStyle(Theme.textSoft)
            } else {
                ForEach(workouts) { (workout: Workout) in
                    NavigationLink { TrainingDetailView(workout: workout) } label: { WorkoutLine(workout: workout) }.buttonStyle(.plain)
                }
            }
        }
    }
}

private struct WorkoutLine: View {
    let workout: Workout

    private var detail: String {
        var parts = ["\(Format.time(workout.start)) Uhr", Format.duration(workout.minutes)]
        if let kcal = workout.energyKcal { parts.append("\(Format.number(kcal)) kcal") }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            Image(systemName: workout.kind.symbol).font(.title3).foregroundStyle(Theme.load).frame(width: 32).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(workout.title ?? workout.kind.name).font(.body).foregroundStyle(Theme.text)
                Text(detail).font(.footnote.monospacedDigit()).foregroundStyle(Theme.textSoft)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.textFaint).accessibilityHidden(true)
        }
        .frame(minHeight: 44).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Tageskurve mit dem Zielbereich als Band.
private struct LoadCurve: View {
    let load: LoadReport, day: DayKey
    @State private var selection: Date?

    var body: some View {
        CardSection(title: "Verlauf des Tages") {
            if load.curve.count < 2 {
                Text("Die Kurve erscheint, sobald der Tag ein paar Stunden Daten hat.").font(.subheadline).foregroundStyle(Theme.textSoft)
            } else {
                let pick = load.curve.nearest(to: selection)
                ChartReadout(caption: pick.map { "Um \(Format.time($0.date)) Uhr" } ?? (day == .today ? "Stand \(Format.time(load.curve.last?.date ?? day.start())) Uhr" : "Am Tagesende"),
                             value: Format.number(pick?.value ?? load.score))
                chart(pick)
                Text(load.isLimitOnly ? "Das helle Band endet an deiner Obergrenze." : "Das helle Band ist dein Zielbereich.").font(.footnote).foregroundStyle(Theme.textFaint)
            }
        }
    }

    private func chart(_ pick: Sample?) -> some View {
        Chart {
            RectangleMark(xStart: .value("Von", day.interval.lowerBound), xEnd: .value("Bis", day.interval.upperBound),
                          yStart: .value("Unten", load.targetLow), yEnd: .value("Oben", load.targetHigh))
                .foregroundStyle(Theme.load.opacity(0.14))
            ForEach(load.curve, id: \.date) { (s: Sample) in
                AreaMark(x: .value("Zeit", s.date), y: .value("Belastung", s.value))
                    .foregroundStyle(LinearGradient(colors: [Theme.load.opacity(0.34), Theme.load.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
            }
            ForEach(load.curve, id: \.date) { (s: Sample) in
                LineMark(x: .value("Zeit", s.date), y: .value("Belastung", s.value))
                    .foregroundStyle(Theme.load).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round)).interpolationMethod(.monotone)
            }
            selectionMark(pick)
        }
        .chartYScale(domain: 0...100)
        .chartXSelection(value: $selection)
        .hourAxis(day.interval).valueAxis([0, 50, 100])
        .frame(height: 200)
        .sensoryFeedback(.selection, trigger: pick?.date)
        .chartSummary("Belastung im Tagesverlauf, zuletzt \(Format.number(load.score)), \(load.target.text)")
    }
}

/// Woher die Belastung kommt.
private struct ShareSection: View {
    let load: LoadReport

    private struct Share: Identifiable { let id: String, points: Double, color: Color, note: String }

    private var shares: [Share] {
        [Share(id: "Herz-Kreislauf", points: load.cardio, color: Theme.load, note: "Training mit erhöhtem Puls"),
         Share(id: "Muskeln", points: load.muscular, color: Theme.recovery, note: "Sätze und Gewichte"),
         Share(id: "Alltag", points: load.everyday, color: Theme.sleep, note: "Schritte und Bewegung nebenbei")]
    }

    var body: some View {
        let total = shares.reduce(0) { $0 + $1.points }
        CardSection(title: "So setzt sich der Wert zusammen") {
            if total <= 0 {
                Text("Bisher ist noch keine messbare Belastung dazugekommen.").font(.subheadline).foregroundStyle(Theme.textSoft)
            } else {
                bar(total)
                ForEach(shares) { (share: Share) in row(share, total: total) }
            }
        }
    }

    private func bar(_ total: Double) -> some View {
        let visible = shares.filter { $0.points > 0 }
        return GeometryReader { (geo: GeometryProxy) in
            let room = geo.size.width - CGFloat(max(visible.count - 1, 0)) * 3
            HStack(spacing: 3) {
                ForEach(visible) { (share: Share) in
                    Capsule().fill(share.color).frame(width: max(0, room * CGFloat(share.points / total)))
                }
            }
        }
        .frame(height: 12).accessibilityHidden(true)
    }

    private func row(_ share: Share, total: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            Circle().fill(share.color).frame(width: 8, height: 8).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(share.id).font(.subheadline).foregroundStyle(Theme.text)
                Text(share.note).font(.footnote).foregroundStyle(Theme.textFaint)
            }
            Spacer()
            Text(Format.percent(share.points / total)).font(.body.monospacedDigit()).foregroundStyle(Theme.text)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ZoneSection: View {
    let minutes: [Double], workouts: [Workout]

    /// Nennt den Grund, wenn es ein Training gab, aber keine Zonen.
    private var emptyText: String {
        guard !workouts.isEmpty, workouts.allSatisfy(\.heartRate.isEmpty) else { return "An diesem Tag ist keine Zeit in Pulszonen aufgezeichnet." }
        let single = workouts.count == 1
        if workouts.allSatisfy(\.isManual) {
            return "\(single ? "Dein Training wurde" : "Deine Trainings wurden") ohne Uhr eingetragen. Ohne Pulsmessung gibt es keine Zonen, für die Belastung zählen Dauer und Anstrengung."
        }
        if workouts.contains(where: { $0.recordedAverageHeartRate != nil }) { return "Dein Puls lag im Training unter Zone 1." }
        return "Zu \(single ? "deinem Training" : "deinen Trainings") gibt es keine Pulsmessung, deshalb fehlen die Zonen."
    }

    var body: some View {
        let longest = minutes.max() ?? 0
        CardSection(title: "Zeit in Pulszonen") {
            if longest <= 0 {
                Text(emptyText).font(.subheadline).foregroundStyle(Theme.textSoft)
            } else {
                ForEach(Array(minutes.prefix(5).enumerated()), id: \.offset) { (index: Int, value: Double) in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(TrainingText.zone(index + 1)).foregroundStyle(Theme.text)
                            Spacer()
                            Text(Format.duration(value)).foregroundStyle(Theme.textSoft)
                        }
                        .font(.subheadline.monospacedDigit())
                        LevelBar(value: value / longest, color: Theme.zone(index))
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
