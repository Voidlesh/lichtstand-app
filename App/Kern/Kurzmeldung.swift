import Foundation

/// So lange bleibt eine Meldung wie „Kopiert“ oder die Pause beim Krafttraining stehen, bevor sie von selbst verschwindet.
/// Im Bedientest mit nachgestelltem Server oder `-meldung-steht` bleibt sie bis zum Ruf `Halt.meldung`: Auf einem langsamen Mac war sie weg, bevor der Test hinsah.
enum Kurzmeldung {
    static func wait(_ duration: Duration) async {
        #if DEBUG
        if NachgestellterServer.isOn || Pruefansicht.holdsNotices { await Halt.meldung.wait(); return }
        #endif
        try? await Task.sleep(for: duration)
    }
}
