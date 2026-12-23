import LichtstandKit
import LichtstandUI
import SwiftUI

/// Waagerecht blättern: Steuerung, Messwerte oder Satz, Übungsliste.
struct ActiveTrainingView: View {
    @Environment(TrainingRunner.self) private var runner
    @Environment(\.isLuminanceReduced) private var isDimmed
    @State private var page = Page.first
    private enum Page: Hashable {
        case controls, main, list
        static var first: Page {
            #if DEBUG
            if Pruefansicht.training == .steuerung { return .controls }
            if Pruefansicht.training == .uebungen { return .list }
            #endif
            return .main
        }
    }

    var body: some View {
        TabView(selection: $page) {
            ControlsView().tag(Page.controls)
            if runner.flow != nil {
                StrengthPage().tag(Page.main)
                ExerciseList { page = .main }.tag(Page.list)
            } else {
                MetricsView().tag(Page.main)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: isDimmed ? .never : .automatic))
        .background { NightGlow(color: Theme.load) }
        .onChange(of: isDimmed) { _, dimmed in if dimmed, page == .controls { page = .main } }
        .onChange(of: runner.isPaused) { page = .main }
    }
}

struct ControlsView: View {
    @Environment(TrainingRunner.self) private var runner
    @State private var isAsking = false

    var body: some View {
        VStack(spacing: Theme.Space.s) {
            Text(runner.title).font(.system(.headline, design: .serif)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
            Button { runner.togglePause() } label: {
                Label(runner.isPaused ? "Weiter" : "Pause", systemImage: runner.isPaused ? "play.fill" : "pause.fill").frame(maxWidth: .infinity)
            }.buttonStyle(.glass)
            Button { isAsking = true } label: { Label("Beenden", systemImage: "stop.fill").frame(maxWidth: .infinity) }
                .buttonStyle(.glass).foregroundStyle(Theme.attention)
        }
        .padding(.horizontal, Theme.Space.s)
        .confirmationDialog("Training beenden?", isPresented: $isAsking, titleVisibility: .visible) {
            Button("Beenden und sichern") { runner.finish() }
            Button("Verwerfen", role: .destructive) { runner.discard() }
            Button("Weiter trainieren", role: .cancel) { isAsking = false }
        }
    }
}

/// Trainingszeit. Im Always-On-Zustand nur Minuten, weil die Anzeige dann seltener erneuert wird.
struct ElapsedText: View {
    @Environment(TrainingRunner.self) private var runner
    @Environment(\.isLuminanceReduced) private var isDimmed
    var body: some View {
        TimelineView(.periodic(from: runner.started ?? .now, by: isDimmed ? 60 : 1)) { context in
            let seconds = runner.elapsed(at: context.date)
            Text(isDimmed ? "\(Int(seconds / 60)) Min." : WatchText.clock(seconds))
        }
        .foregroundStyle(runner.isPaused ? Theme.textFaint : Theme.text)
    }
}

struct MetricsView: View {
    @Environment(TrainingRunner.self) private var runner

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                ElapsedText().font(.figure(34)).lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 4)
                if runner.isPaused { Text("Pause").font(.footnote).foregroundStyle(Theme.recovery) }
            }
            PulseRow()
            Spacer(minLength: 2)
            HStack(alignment: .top) {
                value("Aktiv", runner.reading.kcal.map { Format.number($0) }, "kcal")
                if runner.measuresDistance {
                    value("Strecke", runner.reading.meters.map { Format.number($0 / 1000, digits: 2) }, "km")
                } else {
                    value("Ø Puls", runner.reading.average.map { Format.number($0) }, "S/min")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, Theme.Space.s)
    }

    private func value(_ name: String, _ value: String?, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).font(.caption2).foregroundStyle(Theme.textSoft)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value ?? "–").font(.figure(24)).foregroundStyle(Theme.text)
                Text(unit).font(.caption2).foregroundStyle(Theme.textFaint)
            }.lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Puls mit Zone 1–5 nach dem Maximalpuls vom iPhone.
struct PulseRow: View {
    @Environment(TrainingRunner.self) private var runner
    @Environment(WatchModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "heart.fill").font(.footnote).foregroundStyle(Theme.attention).accessibilityHidden(true)
                Text(runner.reading.heartRate.map { Format.number($0) } ?? "–").font(.figure(34)).foregroundStyle(Theme.text)
                Text("S/min").font(.caption2).foregroundStyle(Theme.textFaint)
                Spacer(minLength: 2)
                Text(zoneText).font(.footnote).foregroundStyle(zone.map { $0 > 0 ? Theme.zone($0 - 1) : Theme.textSoft } ?? Theme.textFaint)
            }.lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 3) {
                ForEach(1..<6, id: \.self) { index in
                    Capsule().fill(Theme.zone(index - 1).opacity(zone == index ? 1 : 0.22)).frame(height: zone == index ? 8 : 5)
                }
            }.frame(height: 8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Puls")
        .accessibilityValue(runner.reading.heartRate.map { "\(Int($0.rounded())) Schläge pro Minute, \(zoneText)" } ?? "keine Messung")
    }

    /// 0 = unter Zone 1.
    private var zone: Int? {
        guard let pulse = runner.reading.heartRate, let highest = model.state?.maxHeartRate, highest > 0 else { return nil }
        return HeartZones.zone(pulse, maximum: highest)
    }
    private var zoneText: String { zone.map { $0 == 0 ? "unter Zone 1" : "Zone \($0)" } ?? "Zone –" }
}
