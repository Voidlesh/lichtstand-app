#if DEBUG
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Nur für Bilder: alle Zustände der Standkarte und die Erklärkarte aus fest gebauten Berichten.
struct ZyklusFaelle: View {
    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Space.m) {
                ForEach(Array(Self.reports.enumerated()), id: \.offset) { ZyklusStandKarte(report: $0.element) }
                ZyklusErklaerung(kinds: [.wristTemperature, .restingHeartRate, .hrv], comparison: Self.comparison, isToday: true)
                ZyklusVergleich(comparison: Self.comparison)
            }
            .padding(Theme.Space.l)
        }
        .pageBackground()
        .navigationTitle("Zyklus-Zustände").navigationBarTitleDisplayMode(.inline)
    }

    /// Was in der Liste oben keinen Platz im Bild hat: Kapsel in der Spanne, Kalender in der Pause, Leerkarte.
    struct Weitere: View {
        @State private var selected = DayKey.today

        var body: some View {
            ScrollView {
                VStack(spacing: Theme.Space.m) {
                    // Zuerst: Der Hintergrund des Kalenders reicht weit nach oben und verdeckte alles darüber.
                    ZyklusKalender(report: ZyklusFaelle.report([28, 28, 28], day: 10, pauses: [CyclePause(start: DayKey.today.adding(-40), end: nil)]), selected: $selected)
                    ZyklusKapsel(report: ZyklusFaelle.report([28, 28, 28], day: 28))
                    ZyklusStandKarte(report: ZyklusFaelle.report(nil, day: 0))
                }
                .padding(Theme.Space.l)
            }
            .pageBackground()
        }
    }

    private static let comparison: [CycleReport.Comparison] = [
        .init(kind: .wristTemperature, difference: 0.3, cycles: 6), .init(kind: .restingHeartRate, difference: 2, cycles: 6),
        .init(kind: .hrv, difference: -5, cycles: 5),
    ]

    private static var reports: [CycleReport] {
        [report([29, 27, 30, 28, 31, 28], day: 21), report([28, 28, 28], day: 34), report([], day: 3), report([28], day: 10),
         report([28, 29], day: 10), report([24, 28, 38, 30], day: 10), report([28, 28, 28], day: 76),
         report([28, 28, 28], day: 10, pauses: [CyclePause(start: DayKey.today.adding(-40), end: nil)]),
         report([28, 28, 28], day: 10, estimates: false), report(nil, day: 0)]
    }

    /// Beginne rückwärts aus den Längen (alt → neu) und dem Zyklustag heute. `nil` = gar keine Periode.
    fileprivate static func report(_ lengths: [Int]?, day: Int, pauses: [CyclePause] = [], estimates: Bool = true) -> CycleReport {
        var data = CycleData(pauses: pauses)
        if let lengths {
            var starts = [DayKey.today.adding(1 - day)]
            for length in lengths.reversed() { starts.insert(starts[0].adding(-length), at: 0) }
            for start in starts { for offset in 0..<5 where start.adding(offset) <= .today { data.own[start.adding(offset)] = .medium } }
        }
        return CycleModel.report(data, records: [:], today: .today, estimates: estimates)
    }
}
#endif
