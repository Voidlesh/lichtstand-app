import Foundation

/// So lange bleibt eine Meldung wie „Kopiert“ stehen, bevor sie von selbst verschwindet.
/// Im Bedientest mit nachgestelltem Server bleibt sie bis zum Ruf `Halt.meldung`: Auf einem langsamen Mac war sie weg, bevor der Test hinsah.
enum Kurzmeldung {
    static func wait(_ duration: Duration) async {
        #if DEBUG
        if NachgestellterServer.isOn { await Halt.meldung.wait(); return }
        #endif
        try? await Task.sleep(for: duration)
    }
}
