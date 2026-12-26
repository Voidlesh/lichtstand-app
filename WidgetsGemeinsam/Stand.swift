import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI
import WidgetKit

// Gemeinsame Grundlage der Widgets auf iPhone und Uhr.

/// Stand zu einem Zeitpunkt. An einem anderen Tag als dem des Stands gibt es keine Werte.
struct StandEntry: TimelineEntry {
    let date: Date
    let snapshot: Snapshot?

    var today: Snapshot? { snapshot.flatMap { $0.day == DayKey(date) ? $0 : nil } }
    var bedtime: Date? { snapshot?.bedtime.flatMap { today != nil || $0 > date ? $0 : nil } }

    /// Beispiel für die Widget-Auswahl, solange es noch keinen echten Stand gibt.
    static func sample(_ now: Date) -> StandEntry {
        let start = DayKey(now).start()
        let energy = [38.0, 62, 84, 80, 71, 66, 58, 49], stress = [12.0, 10, 24, 41, 55, 38, 46, 30]
        // Die Kurve endet jetzt: Unter dem Diagramm steht „Stand“ mit dieser Uhrzeit.
        let step = max(now.timeIntervalSince(start), 3600) / Double(energy.count - 1)
        let curve = { (values: [Double]) -> [Sample] in values.enumerated().map { Sample(start.addingTimeInterval(Double($0.offset) * step), $0.element) } }
        return StandEntry(date: now, snapshot: Snapshot(
            day: DayKey(now), updated: now, sleep: 81, recovery: 74, load: 42, targetLow: 45, targetHigh: 65, stress: 30, energy: 49,
            sleepMinutes: 446, needMinutes: 485, energyCurve: curve(energy), stressCurve: curve(stress),
            waterMl: 1250, waterGoalMl: 2500, bedtime: start.addingTimeInterval(81_900), tonightNeedMinutes: 495))
    }
}

enum StandTimeline {
    static func current(isPreview: Bool, now: Date = Date()) -> StandEntry {
        let entry = StandEntry(date: now, snapshot: SharedContainer.loadSnapshot())
        return isPreview && entry.today == nil ? .sample(now) : entry
    }

    /// Jetzt, Tageswechsel und, falls sie danach liegt, die Zubettgehzeit. Neu gelesen wird spätestens nach einer Stunde.
    static func make(now: Date = Date()) -> Timeline<StandEntry> {
        let snapshot = SharedContainer.loadSnapshot(), midnight = DayKey(now).adding(1).start()
        var dates = [now, midnight]
        if let bedtime = snapshot?.bedtime, bedtime > midnight { dates.append(bedtime.addingTimeInterval(1)) }
        return Timeline(entries: dates.map { StandEntry(date: $0, snapshot: snapshot) }, policy: .after(min(midnight.addingTimeInterval(60), now.addingTimeInterval(3600))))
    }
}

struct StandProvider: TimelineProvider {
    func placeholder(in context: Context) -> StandEntry { .sample(Date()) }
    func getSnapshot(in context: Context, completion: @escaping (StandEntry) -> Void) { completion(StandTimeline.current(isPreview: context.isPreview)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<StandEntry>) -> Void) { completion(StandTimeline.make()) }
}

enum Metric: String, CaseIterable {
    case recovery, load, sleep, energy, stress

    var name: String {
        switch self { case .recovery: "Erholung"; case .load: "Belastung"; case .sleep: "Schlaf"; case .energy: "Energie"; case .stress: "Stress" }
    }
    var symbol: String {
        switch self { case .recovery: "leaf.fill"; case .load: "flame.fill"; case .sleep: "moon.fill"; case .energy: "bolt.fill"; case .stress: "waveform.path.ecg" }
    }
    var color: Color {
        switch self { case .recovery: Theme.recovery; case .energy: Theme.energy; case .load: Theme.load; case .sleep: Theme.sleep; case .stress: Theme.neutral }
    }
    var ramp: Ramp {
        switch self { case .recovery: .recovery; case .energy: .energy; case .load: .load; case .sleep: .sleep; case .stress: .stress }
    }
    func value(_ snapshot: Snapshot?) -> Double? {
        switch self {
        case .recovery: snapshot?.recovery
        case .load: snapshot?.load
        case .sleep: snapshot?.sleep
        case .energy: snapshot?.energy
        case .stress: snapshot?.stress
        }
    }
    func text(_ snapshot: Snapshot?) -> String { value(snapshot).map { "\(Int($0.rounded()))" } ?? "–" }
    func spoken(_ snapshot: Snapshot?) -> String { value(snapshot).map { "\(Int($0.rounded())) \(isPercent ? "Prozent" : "von 100")" } ?? "keine Daten" }
    /// Die drei Hauptwerte sind Prozentwerte, Energie und Stress Punkte auf einer Skala bis 100.
    var isPercent: Bool { self != .energy && self != .stress }
    /// Wert mit Einheit für Zeilen: „74 %“.
    func inline(_ snapshot: Snapshot?) -> String { text(snapshot) + (isPercent && value(snapshot) != nil ? " %" : "") }
    /// Sichtbarer Name in schmalen Zeilen: „Stress Ø“ beim Tagesmittel. Vorgelesen wird `label`.
    func title(_ snapshot: Snapshot?) -> String {
        name + (self == .stress && snapshot?.stressIsAverage == true ? " Ø" : "") + (snapshot?.isDemo == true ? " (Beispiel)" : "")
    }
    /// Name mit dem Hinweis auf Tagesmittel und Demo-Modus.
    func label(_ snapshot: Snapshot?) -> String {
        name + (self == .stress && snapshot?.stressIsAverage == true ? ", Tagesmittel" : "") + (snapshot?.isDemo == true ? " (Beispiel)" : "")
    }
    /// Zielbereich, nur bei der Belastung.
    func target(_ snapshot: Snapshot?) -> LoadTarget? { self == .load ? snapshot?.target : nil }
    /// Ziel der Belastung, beim Stress der Hinweis auf das Tagesmittel.
    func note(_ snapshot: Snapshot?) -> String? { self == .stress && snapshot?.stressIsAverage == true ? "Mittel" : target(snapshot)?.text }
}

/// Ring für Widgets und Komplikationen. Einfarbig und getönt zählt nur die Deckkraft, deshalb liegen Rille und Ziel dort durchscheinend unter dem Stand.
struct WidgetRing: View {
    let fraction: Double, ramp: Ramp, lineWidth: CGFloat
    var target: ClosedRange<Double>?
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        ZStack {
            if mode == .fullColor {
                RingArc(fraction, ramp: ramp, lineWidth: lineWidth, target: target, track: Theme.cardStrong)
            } else {
                MiniRing(0, color: Theme.text, lineWidth: lineWidth, track: Theme.text.opacity(0.2))
                if let target {
                    Circle().inset(by: lineWidth / 2).trim(from: target.lowerBound / 100, to: target.upperBound / 100)
                        .stroke(Theme.text.opacity(0.35), lineWidth: lineWidth).rotationEffect(.degrees(-90))
                }
                MiniRing(fraction, color: Theme.text, lineWidth: lineWidth, track: Color.clear)
            }
        }.widgetAccentable()
    }
}

/// Strichbalken für die Energie, einfarbig als schlichter Balken.
struct WidgetTicks: View {
    let fraction: Double
    var height: CGFloat = 15
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        if mode == .fullColor {
            TickBar(fraction, height: height)
        } else {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.text.opacity(0.2))
                    Capsule().fill(Theme.text).frame(width: geo.size.width * min(max(fraction, 0), 1))
                }
            }.frame(height: height * 0.55).widgetAccentable().accessibilityHidden(true)
        }
    }
}

/// Ring mit Zahl für einen der fünf Werte.
struct MetricRing: View {
    let metric: Metric, snapshot: Snapshot?, size: CGFloat
    /// `marksDemo` aus, wenn das Widget „Beispiel“ schon selbst nennt.
    var showsSymbol = false, showsUnit = false, marksDemo = true

    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width, geo.size.height)
            ZStack {
                WidgetRing(fraction: (metric.value(snapshot) ?? 0) / 100, ramp: metric.ramp, lineWidth: width * 0.11, target: metric.target(snapshot)?.range)
                VStack(spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text.ganz(metric.text(snapshot)).font(.figure(size))
                        if showsUnit, metric.isPercent, metric.value(snapshot) != nil { Text("%").font(.system(size: size * 0.6, weight: .semibold)) }
                    }.lineLimit(1).minimumScaleFactor(0.5)
                    // Rund ist nur Platz für eines von beiden, und Beispieldaten müssen erkennbar sein.
                    if showsSymbol {
                        if marksDemo, snapshot?.isDemo == true { Text("Bsp.").font(.system(size: size * 0.45, weight: .semibold)) }
                        else { Image(systemName: metric.symbol).font(.system(size: size * 0.5)).foregroundStyle(metric.color) }
                    }
                }
                .foregroundStyle(Theme.text).padding(.horizontal, width * 0.14)
            }
            .frame(width: width, height: width).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(metric.label(snapshot))
        .accessibilityValue(metric.spoken(snapshot))
    }
}

/// Zeile unter den Werten, solange der Demo-Modus an ist.
struct DemoLine: View {
    let snapshot: Snapshot?
    var body: some View {
        if snapshot?.isDemo == true {
            Text("Beispieldaten").font(.system(size: 10)).foregroundStyle(Theme.textSoft).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

/// Tageskurve 0…100.
struct StillCurve: View {
    let name: String, samples: [Sample], color: Color
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        Chart(samples, id: \.date) { sample in
            AreaMark(x: .value("Zeit", sample.date), y: .value(name, sample.value))
                .foregroundStyle(color.opacity(mode == .fullColor ? 0.25 : 0.18))
            LineMark(x: .value("Zeit", sample.date), y: .value(name, sample.value))
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .chartYScale(domain: 0...100)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .widgetAccentable()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) im Tagesverlauf")
        .accessibilityValue(summary)
    }
    private var summary: String {
        let values = samples.map(\.value)
        guard let low = values.min(), let high = values.max() else { return "keine Daten" }
        return "zwischen \(Int(low.rounded())) und \(Int(high.rounded()))"
    }
}
