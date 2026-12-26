import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

struct SchlafView: View {
    @Environment(AppModel.self) private var model
    @State private var showsNeed = false

    var body: some View {
        let record = model.record(model.selectedDay)
        DetailPage(title: "Schlaf", look: .night, about: about) {
            if let sleep = model.selected?.sleep {
                DetailHero(label: "Schlaf", value: sleep.score, ramp: .sleep, headline: sleep.headline, standing: sleep.standing)
                alarm
                VStack(spacing: Abstand.card) {
                    if let session = record?.sleep, session.segments.contains(where: { $0.stage != .inBed }) { Hypnogram(session: session) }
                    StageTiles(report: sleep)
                    needRow(sleep)
                }
                HinweisStapel(briefings: (model.selected?.briefings ?? []).filter { $0.topic == .sleep }).id(model.selectedDay)
                facts(sleep)
                PartsSection(parts: sleep.parts, color: Theme.sleep)
            } else {
                EmptyNote(symbol: "moon.zzz", title: "Keine Nacht aufgezeichnet", text: "Trage deine Apple Watch im Schlaf und schalte in der Health-App den Schlaffokus ein.")
                alarm
            }
            if let naps = record?.naps, !naps.isEmpty { napSection(naps) }
            SleepBalanceSection(debt: model.selected?.sleep?.debtMinutes)
            if model.selectedDay == .today { TonightSection(plan: model.selected?.sleep?.tonight) }
            TwoWeekSection(title: "Schlafwert, 14 Tage", ramp: .sleep, metric: .sleepScore, text: { "\(Format.number($0)) %" }) { $0.sleep?.score }
        }
        .sheet(isPresented: $showsNeed) { if let sleep = model.selected?.sleep { SleepNeedSheet(sleep: sleep) } }
    }

    /// Weit oben: Die Uhr verweist für den Wecker hierher.
    @ViewBuilder private var alarm: some View { if model.selectedDay == .today { WeckerAbschnitt() } }

    private var about: [String] {
        ["Der Wert fasst zusammen, wie gut deine Nacht zu deinem Bedarf gepasst hat. Welche Teile dabei wie stark zählen, steht auf der Seite als Anteil.",
         "Schlafphasen schätzt die Uhr aus Bewegung und Puls. Einzelne Minuten sind ungenau, der Trend über mehrere Nächte ist verlässlicher.",
         "Die Anteile der Phasen beziehen sich auf die ganze Nacht mit der wachen Zeit. Zusammen ergeben sie 100 %.",
         "Das Defizit sammelt fehlenden Schlaf der letzten 14 Nächte. Jüngere Nächte zählen dabei stärker."]
    }

    /// Der Bedarf der kommenden Nacht steht weiter unten auf der Seite.
    private var needTitle: String { model.selectedDay == .today ? "Schlafbedarf letzte Nacht" : "Schlafbedarf dieser Nacht" }

    private func needRow(_ sleep: SleepReport) -> some View {
        Button { showsNeed = true } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Space.s) {
                    Text.ganz(needTitle); Spacer(minLength: Theme.Space.s); Text.ganz(Format.duration(sleep.needMinutes)); arrow
                }
                .fixedSize(horizontal: false, vertical: true).lineLimit(1)
                VStack(alignment: .leading, spacing: 2) { Text.ganz(needTitle); HStack { Text.ganz(Format.duration(sleep.needMinutes)); arrow } }
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).frame(minHeight: 22).glassCard(padding: 14, radius: 22)
        }
        .buttonStyle(.card)
    }
    private var arrow: some View { Image(systemName: "arrow.right").foregroundStyle(Theme.textSoft).accessibilityHidden(true) }

    private func facts(_ sleep: SleepReport) -> some View {
        CardSection(title: "Die Nacht im Einzelnen") {
            TileGrid {
                StatTile("Geschlafen", value: HeuteText.compactDuration(sleep.asleepMinutes))
                StatTile("Zeit im Bett", value: HeuteText.compactDuration(sleep.inBedMinutes))
                StatTile("Ins Bett", value: Format.time(sleep.bedtime), unit: "Uhr")
                StatTile("Aufgewacht", value: Format.time(sleep.wakeTime), unit: "Uhr")
                StatTile("Effizienz", value: Format.number(sleep.efficiency * 100), unit: "%")
                StatTile("Wachphasen", value: Format.number(Double(sleep.awakenings)), unit: "ab 5 Min.")
                if let latency = sleep.latencyMinutes { StatTile("Einschlafen", value: HeuteText.compactDuration(latency)) }
            }
        }
    }

    private func napSection(_ naps: [SleepSession]) -> some View {
        CardSection(title: "Nickerchen") {
            ForEach(naps) { (nap: SleepSession) in
                ValueLine("\(Format.time(nap.start)) bis \(Format.clock(nap.end))", Format.duration(nap.asleepMinutes)).font(.subheadline)
            }
        }
    }
}

/// Bedarf, Schlaf und Defizit der gewählten Nacht zum Nachrechnen.
private struct SleepNeedSheet: View {
    let sleep: SleepReport
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let gap = sleep.asleepMinutes - sleep.needMinutes
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    VStack(spacing: Theme.Space.m) {
                        ValueLine("Bedarf", Format.duration(sleep.needMinutes))
                        ValueLine("Geschlafen", Format.duration(sleep.asleepMinutes))
                        ValueLine(gap < 0 ? "Es fehlten" : "Mehr als nötig", Format.duration(abs(gap)), color: gap < -20 ? Theme.attention : Theme.good)
                        ValueLine("Offenes Defizit aus 14 Nächten", sleep.debtMinutes < 1 ? "keines" : Format.duration(sleep.debtMinutes))
                    }
                    .font(.subheadline).glassCard()
                    Text.ganz("Zu deinem Grundbedarf kommen Belastung und Defizit dazu, ein Nickerchen zählt dagegen. Einen festen Grundbedarf stellst du im Profil ein.")
                        .font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
                }
                .padding(Theme.Space.l)
            }
            .nightSkyBackground()
            .navigationTitle("Schlafbedarf").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
        }
        .blattHoehe([.medium, .large])
    }
}

/// Phasen der Nacht als Treppe, senkrecht verbunden. Antippen oder Ziehen zeigt eine Phase in der Überschrift.
private struct Hypnogram: View {
    let session: SleepSession
    @State private var selection: Date?

    private struct Step: Identifiable { let id: Int, time: Date, from: Double, to: Double, low: Color, high: Color }

    private var segments: [SleepSegment] { session.segments.filter { $0.stage != .inBed } }
    private var hasStages: Bool { session.hasStages }

    private func level(_ stage: SleepStage) -> Double {
        guard hasStages else { return stage == .awake ? 1 : 0 }
        return switch stage { case .awake, .inBed: 3; case .rem: 2; case .core, .asleep: 1; case .deep: 0 }
    }

    private var steps: [Step] {
        let list = segments
        guard list.count > 1 else { return [] }
        return (1..<list.count).compactMap { (i: Int) -> Step? in
            let before = level(list[i - 1].stage), after = level(list[i].stage)
            // Lücken in der Aufzeichnung bleiben sichtbar.
            guard before != after, list[i].start.timeIntervalSince(list[i - 1].end) < 120 else { return nil }
            let first = Theme.color(list[i - 1].stage), second = Theme.color(list[i].stage)
            return Step(id: i, time: list[i].start, from: min(before, after), to: max(before, after), low: before < after ? first : second, high: before < after ? second : first)
        }
    }

    private var picked: SleepSegment? {
        guard let selection else { return nil }
        return segments.first { $0.start <= selection && selection < $0.end }
    }

    var body: some View {
        let pick = picked
        VStack(alignment: .leading, spacing: Abstand.header) {
            SectionHeader("Schlafphasen") { Text.ganz(readout(pick)).monospacedDigit().contentTransition(.numericText()) }
            VStack(spacing: Theme.Space.s) {
                chart(pick)
                HStack {
                    edge("moon.fill", session.start, "Beginn um")
                    Spacer()
                    edge("sun.max.fill", session.end, "Ende um")
                }
            }
            .padding(Theme.Space.l)
            .background(Theme.nightTrack, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.nightLine, lineWidth: 1) }
        }
    }

    private func readout(_ pick: SleepSegment?) -> String {
        guard let pick else { return "\(Format.duration(session.asleepMinutes)) Schlaf" }
        return "\(pick.stage.name), \(Format.time(pick.start)) bis \(Format.time(pick.end))"
    }

    private func edge(_ symbol: String, _ date: Date, _ spoken: String) -> some View {
        HStack(spacing: 4) { Image(systemName: symbol).imageScale(.small); Text.ganz(Format.time(date)).monospacedDigit() }
            .font(.caption).foregroundStyle(Theme.textSoft)
            .accessibilityElement(children: .ignore).accessibilityLabel("\(spoken) \(Format.clock(date))")
    }

    private func chart(_ pick: SleepSegment?) -> some View {
        Chart {
            ForEach(hasStages ? [-0.5, 0.5, 1.5, 2.5] : [-0.5, 0.5], id: \.self) { (line: Double) in
                RuleMark(y: .value("Stufe", line)).foregroundStyle(Theme.nightLine.opacity(0.7)).lineStyle(StrokeStyle(lineWidth: 1))
            }
            ForEach(steps) { (step: Step) in
                RuleMark(x: .value("Wechsel", step.time), yStart: .value("Von", step.from), yEnd: .value("Nach", step.to))
                    .foregroundStyle(LinearGradient(colors: [step.high, step.low], startPoint: .top, endPoint: .bottom).opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1.2))
            }
            ForEach(segments, id: \.self) { (part: SleepSegment) in
                RectangleMark(xStart: .value("Beginn", part.start), xEnd: .value("Ende", part.end),
                              yStart: .value("Unten", level(part.stage) - 0.33), yEnd: .value("Oben", level(part.stage) + 0.33))
                    .foregroundStyle(Theme.color(part.stage).opacity(pick == nil || pick == part ? 1 : 0.35))
                    .cornerRadius(3)
            }
        }
        .chartYScale(domain: -0.5...(hasStages ? 3.5 : 1.5))
        .chartXScale(domain: session.start...max(session.end, session.start.addingTimeInterval(60)))
        .chartXSelection(value: $selection)
        .chartXAxis(.hidden).chartYAxis(.hidden)
        .frame(height: hasStages ? 170 : 90)
        .sensoryFeedback(.selection, trigger: pick)
        .chartSummary("Schlafverlauf von \(Format.time(session.start)) bis \(Format.clock(session.end)), \(Format.duration(session.asleepMinutes)) geschlafen")
    }
}

/// Dauer und Anteil jeder Phase.
private struct StageTiles: View {
    let report: SleepReport
    private let order: [SleepStage] = [.awake, .rem, .core, .deep, .asleep]

    var body: some View {
        let shown = order.filter { (report.stageMinutes[$0] ?? 0) > 0 }
        if !shown.isEmpty { PairGrid { ForEach(shown, id: \.self) { (stage: SleepStage) in tile(stage) } } }
    }

    private func name(_ stage: SleepStage) -> String {
        switch stage { case .core: "Kern"; case .deep: "Tief"; case .asleep: "Ohne Phase"; default: stage.name }
    }

    private func tile(_ stage: SleepStage) -> some View {
        let minutes = report.stageMinutes[stage] ?? 0
        let share = Double(report.stageShares[stage] ?? 0) / 100
        return HStack(alignment: .bottom, spacing: Theme.Space.xs) {
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz(name(stage)).font(.footnote.weight(.medium)).foregroundStyle(Theme.textSoft)
                Text.ganz(HeuteText.compactDuration(minutes)).scaledFigure(19).foregroundStyle(Theme.text)
                Text.ganz(Format.percent(share)).font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.color(stage))
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            MiniRing(share, color: Theme.color(stage), track: Theme.nightTrack).frame(width: 42, height: 42)
        }
        .glassCard(padding: 14, radius: 22)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stage.name), \(Format.duration(minutes)), \(Format.percent(share)) der Nacht")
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
        VStack(alignment: .leading, spacing: Abstand.header) {
            SectionHeader("Defizit und 14 Nächte") { TrendLink(metric: .sleepDuration) }
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                if nights.compactMap(\.value).isEmpty {
                    Text.ganz("In diesen 14 Tagen ist keine Nacht aufgezeichnet.").font(.subheadline).foregroundStyle(Theme.textSoft)
                } else {
                    readout(nights, needs)
                    chart(nights, needs)
                    Text.ganz("Die gestrichelte Linie ist dein Bedarf.").font(.footnote).foregroundStyle(Theme.textFaint)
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
        .chartYScale(domain: 0...top)
        .chartXSelection(value: $selection)
        .dayAxis(model.selectedDay.adding(-13).start()...model.selectedDay.adding(1).start(), every: 4)
        .valueAxis([0, 4, 8]) { "\(Format.number($0)) Std." }
        .frame(height: 160)
        .sensoryFeedback(.selection, trigger: key)
        .chartSummary("Schlafdauer der letzten 14 Nächte gegen deinen Bedarf. Offenes Defizit: \(debt.map { Format.duration($0) } ?? "keine Angabe")")
    }
}
