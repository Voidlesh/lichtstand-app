#if DEBUG
import LichtstandKit

extension Kanarienprobe {
    /// Vier Perioden, heute stark, dazu eine Zwischenblutung.
    static let periode = Kanarienprobe(
        clear: { model in
            model.update(\.settings, recompute: false) { $0.cycle.isOn = false }
            model.update(\.cycle, recompute: false) { $0.removeAll() }
            model.refreshCycle()
        },
        fill: { model in
            model.update(\.settings, recompute: false) { $0.cycle.isOn = true }
            model.update(\.cycle, recompute: false) { entries in
                for start in [0, 27, 57, 84] {
                    for offset in 0..<5 { entries.set(.heavy, on: .today.adding(offset - start - 4), keepsDeletion: false) }
                }
                entries.set(.spotting, on: .today.adding(-14), keepsDeletion: false)
            }
            model.refreshCycle()
            return (model.cycle.report?.marks.count ?? 0) > 20
        },
        words: ["Periode", "Zyklus", "Blutung", "Menstru", "Eisprung"])
}
#endif
