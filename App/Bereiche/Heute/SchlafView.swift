import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

struct SchlafView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let record = model.record(model.selectedDay)
        DetailPage(title: "Schlaf", glow: Theme.sleep) {
            if let sleep = model.selected?.sleep {
                DetailHero(label: "Schlaf", value: sleep.score, color: Theme.sleep, word: HeuteText.sleepWord(sleep),
                           wordColor: Theme.color(sleep.standing), headline: sleep.headline)
                facts(sleep)
                if let session = record?.sleep, session.segments.contains(where: { $0.stage != .inBed }) {
                    CardSection(title: "Verlauf der Nacht") { Hypnogram(session: session) }
                }
                StageSection(report: sleep)
                PartsSection(parts: sleep.parts, color: Theme.sleep)
            } else {
                EmptyNote(symbol: "moon.zzz", title: "Keine Nacht aufgezeichnet", text: "Trage deine Apple Watch im Schlaf und schalte in der Health-App den Schlaffokus ein.")
            }
            if let naps = record?.naps, !naps.isEmpty { napSection(naps) }
            SleepBalanceSection(debt: model.selected?.sleep?.debtMinutes)
            if model.selectedDay == .today { TonightSection(plan: model.selected?.sleep?.tonight) }
            TwoWeekSection(title: "Schlafwert, 14 Tage", color: Theme.sleep, metric: .sleepScore) { $0.sleep?.score }
            MeaningSection(
                "Der Wert fasst zusammen, wie gut deine Nacht zu deinem Bedarf gepasst hat. Welche Teile dabei wie stark zählen, steht oben als Anteil.",
                "Schlafphasen schätzt die Uhr aus Bewegung und Puls. Einzelne Minuten sind ungenau, der Trend über mehrere Nächte ist verlässlicher.",
                "Das Defizit sammelt fehlenden Schlaf der letzten 14 Nächte. Jüngere Nächte zählen dabei stärker.")
        }
    }

    private func facts(_ sleep: SleepReport) -> some View {
        TileGrid {
            StatTile("Geschlafen", value: Format.duration(sleep.asleepMinutes))
            StatTile("Bedarf", value: Format.duration(sleep.needMinutes))
            StatTile("Ins Bett", value: Format.time(sleep.bedtime), unit: "Uhr")
            StatTile("Aufgewacht", value: Format.time(sleep.wakeTime), unit: "Uhr")
            StatTile("Effizienz", value: Format.number(sleep.efficiency * 100), unit: "%")
            StatTile("Wachphasen", value: Format.number(Double(sleep.awakenings)), unit: "ab 5 Min.")
            StatTile("Zeit im Bett", value: Format.duration(sleep.inBedMinutes))
            if let latency = sleep.latencyMinutes { StatTile("Einschlafen", value: Format.duration(latency)) }
        }
        .glassCard()
    }

    private func napSection(_ naps: [SleepSession]) -> some View {
        CardSection(title: "Nickerchen") {
            ForEach(naps) { (nap: SleepSession) in
                HStack(alignment: .firstTextBaseline) {
                    Text("\(Format.time(nap.start)) bis \(Format.time(nap.end)) Uhr").foregroundStyle(Theme.textSoft)
                    Spacer()
                    Text(Format.duration(nap.asleepMinutes)).foregroundStyle(Theme.text)
                }
                .font(.subheadline.monospacedDigit())
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Phasen der Nacht als gestufte Bänder, durch feine Linien verbunden.
private struct Hypnogram: View {
    let session: SleepSession
    @State private var selection: Date?

    private struct Step: Identifiable { let id: Int, time: Date, from: Double, to: Double }

    private var segments: [SleepSegment] { session.segments.filter { $0.stage != .inBed } }
    private var hasStages: Bool { session.hasStages }

    private func level(_ stage: SleepStage) -> Double {
        guard hasStages else { return stage == .awake ? 1 : 0 }
        return switch stage { case .awake, .inBed: 3; case .rem: 2; case .core, .asleep: 1; case .deep: 0 }
    }

    private func label(_ level: Double) -> String {
        guard hasStages else { return level == 1 ? SleepStage.awake.name : "Schlaf" }
        let stages: [SleepStage] = [.deep, .core, .rem, .awake]
        let index = Int(level.rounded())
        return stages.indices.contains(index) ? stages[index].name : ""
    }

    private var steps: [Step] {
        let list = segments
        guard list.count > 1 else { return [] }
        return (1..<list.count).compactMap { (i: Int) -> Step? in
            let before = level(list[i - 1].stage), after = level(list[i].stage)
            // Lücken in der Aufzeichnung bleiben sichtbar.
            guard before != after, list[i].start.timeIntervalSince(list[i - 1].end) < 120 else { return nil }
            return Step(id: i, time: list[i].start, from: before, to: after)
        }
    }

    private var picked: SleepSegment? {
        guard let selection else { return nil }
        return segments.first { $0.start <= selection && selection < $0.end }
    }

    var body: some View {
        let pick = picked
        ChartReadout(
            caption: pick.map { "\(Format.time($0.start)) bis \(Format.time($0.end)) Uhr" } ?? "\(Format.time(session.start)) bis \(Format.time(session.end)) Uhr",
            value: pick.map { "\($0.stage == .asleep ? "Schlaf" : $0.stage.name), \(Format.duration($0.minutes))" } ?? Format.duration(session.asleepMinutes))
        chart(pick)
    }

    private func chart(_ pick: SleepSegment?) -> some View {
        Chart {
            ForEach(steps) { (step: Step) in
                RuleMark(x: .value("Wechsel", step.time), yStart: .value("Von", step.from), yEnd: .value("Nach", step.to))
                    .foregroundStyle(Theme.line).lineStyle(StrokeStyle(lineWidth: 1))
            }
            ForEach(segments, id: \.self) { (part: SleepSegment) in
                RectangleMark(xStart: .value("Beginn", part.start), xEnd: .value("Ende", part.end),
                              yStart: .value("Unten", level(part.stage) - 0.3), yEnd: .value("Oben", level(part.stage) + 0.3))
                    .foregroundStyle(Theme.color(part.stage).opacity(pick == nil || pick == part ? 1 : 0.35))
                    .cornerRadius(4)
            }
        }
        .chartXScale(domain: session.start...max(session.end, session.start.addingTimeInterval(60)))
        .chartYScale(domain: -0.5...(hasStages ? 3.5 : 1.5))
        .chartXSelection(value: $selection)
        .hourAxis(every: 2)
        .chartYAxis {
            AxisMarks(position: .leading, values: hasStages ? [0.0, 1.0, 2.0, 3.0] : [0.0, 1.0]) { value in
                AxisValueLabel {
                    if let number = value.as(Double.self) { Text(label(number)).font(.caption2).foregroundStyle(Theme.textSoft) }
                }
            }
        }
        .frame(height: hasStages ? 190 : 110)
        .sensoryFeedback(.selection, trigger: pick)
        .chartSummary("Schlafverlauf von \(Format.time(session.start)) bis \(Format.time(session.end)) Uhr, \(Format.duration(session.asleepMinutes)) geschlafen")
    }
}

private struct StageSection: View {
    let report: SleepReport
    private let order: [SleepStage] = [.deep, .core, .rem, .asleep, .awake]

    var body: some View {
        let rows = order.filter { (report.stageMinutes[$0] ?? 0) > 0 }
        if !rows.isEmpty {
            CardSection(title: "Schlafphasen") {
                ForEach(rows, id: \.self) { (stage: SleepStage) in row(stage) }
            }
        }
    }

    private func row(_ stage: SleepStage) -> some View {
        let minutes = report.stageMinutes[stage] ?? 0
        let base = stage.isAsleep ? report.asleepMinutes : report.inBedMinutes
        let share = base > 0 ? minutes / base : 0
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(stage == .asleep ? "Schlaf ohne Phasenangabe" : stage.name).font(.subheadline).foregroundStyle(Theme.text)
                Spacer()
                Text(Format.duration(minutes)).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.text)
            }
            LevelBar(value: share, color: Theme.color(stage))
            Text("\(Format.percent(share)) \(stage.isAsleep ? "des Schlafs" : "der Zeit im Bett")").font(.footnote).foregroundStyle(Theme.textFaint)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Geschlafene Stunden gegen den Bedarf, 14 Nächte.
private struct SleepBalanceSection: View {
    let debt: Double?
    @Environment(AppModel.self) private var model
    @State private var selection: Date?

    var body: some View {
        let nights = model.dayValues(14) { $0.sleep?.asleepMinutes }
        let needs = model.dayValues(14) { $0.sleep?.needMinutes }
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            SectionHeader("Defizit und 14 Nächte") {
                NavigationLink { VerlaufView(metric: .sleepDuration) } label: {
                    HStack(spacing: Theme.Space.xs) { Text("Mehr"); Image(systemName: "chevron.right").font(.caption.weight(.semibold)) }
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Längeren Verlauf der Schlafdauer öffnen")
            }
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                if nights.compactMap(\.value).isEmpty {
                    Text("In diesen 14 Tagen ist keine Nacht aufgezeichnet.").font(.subheadline).foregroundStyle(Theme.textSoft)
                } else {
                    readout(nights, needs)
                    chart(nights, needs)
                    Text("Die gestrichelte Linie ist dein Bedarf.").font(.footnote).foregroundStyle(Theme.textFaint)
                }
            }
            .glassCard()
        }
    }

    private func readout(_ nights: [DayValue], _ needs: [DayValue]) -> some View {
        guard let selection else {
            return ChartReadout(caption: "Offenes Defizit", value: debt.map { $0 < 1 ? "keines" : Format.duration($0) } ?? "keine Angabe")
        }
        let key = DayKey(selection)
        let slept = nights.first { $0.day == key }?.value, need = needs.first { $0.day == key }?.value
        let caption = HeuteText.shortDay(key.start()) + (need.map { ", Bedarf \(Format.duration($0))" } ?? "")
        return ChartReadout(caption: caption, value: slept.map { Format.duration($0) } ?? "keine Daten")
    }

    private func chart(_ nights: [DayValue], _ needs: [DayValue]) -> some View {
        let key = selection.map { DayKey($0) }
        let highest = (nights + needs).compactMap(\.value).max() ?? 480
        let top = max(10, (highest / 60).rounded(.up))
        return Chart {
            ForEach(nights) { (night: DayValue) in
                if let minutes = night.value {
                    BarMark(x: .value("Nacht", night.day.start(), unit: .day), y: .value("Stunden", minutes / 60), width: .ratio(0.55))
                        .foregroundStyle(Theme.sleep.opacity(key == nil || key == night.day ? 0.9 : 0.35)).cornerRadius(4)
                }
            }
            ForEach(needs) { (item: DayValue) in
                if let minutes = item.value {
                    LineMark(x: .value("Nacht", item.day.start(), unit: .day), y: .value("Stunden", minutes / 60))
                        .foregroundStyle(Theme.text.opacity(0.7)).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 4]))
                }
            }
        }
        .chartXScale(domain: model.selectedDay.adding(-13).start()...model.selectedDay.adding(1).start())
        .chartYScale(domain: 0...top)
        .chartXSelection(value: $selection)
        .dayAxis(every: 4)
        .valueAxis([0, 4, 8]) { "\(Format.number($0)) Std." }
        .frame(height: 160)
        .sensoryFeedback(.selection, trigger: key)
        .chartSummary("Schlafdauer der letzten 14 Nächte gegen deinen Bedarf. Offenes Defizit: \(debt.map { Format.duration($0) } ?? "keine Angabe")")
    }
}
