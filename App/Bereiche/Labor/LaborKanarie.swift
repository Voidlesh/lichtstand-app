#if DEBUG
import LichtstandKit
import SwiftUI

/// Probe für `Kanarienprobe`: Laborwerte und damit das Alter aus Blutwerten.
extension Kanarienprobe {
    static let befund = Kanarienprobe(
        clear: { model in
            model.update(\.labResults, recompute: false) { $0 = [] }
            model.update(\.labMarkers, recompute: false) { $0 = [] }
        },
        fill: { model in
            let demo = DemoData.labResults(today: .today)
            var own = LabMarker.own(name: "Kanarienstoff", unit: "µg/dl")
            own.id = "eigen-00000000-0000-4000-8000-000000000099"
            var field = LabDraft(marker: own)
            field.text = "\(CanaryValue.lab.value)"
            guard let marked = field.result(on: .today, last: nil) else { return false }
            (demo.own + [own]).forEach(model.addLabMarker)
            model.saveLab(demo.results + [marked])
            // Ohne berechnetes Alter wäre die Probe dafür wertlos.
            guard case .ready = PhenoAge.state(model.data.labResults, birthDate: model.data.profile.birthDate) else { return false }
            return model.data.labResults.contains { $0.markerID == own.id && $0.value == CanaryValue.lab.value }
        },
        words: CanaryValue.lab.words + ["Kanarienstoff", "PhenoAge", "Ferritin", "LDL-Cholesterin", "Alter aus Blutwerten"])
}
#endif
