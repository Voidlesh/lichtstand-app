import LichtstandKit
import LichtstandUI
import SwiftUI
import WidgetKit
import XCTest

/// Fotografiert, was hinter den Hauptseiten liegt: Editoren, Auswahlblätter, Widgets.
@MainActor
final class UnterseitenTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    func testTrainingsseiten() {
        showScreens(["plaene", "plan", "vorlage", "routinen", "uebung", "eigeneUebung", "muskeln"], pages: 3)
        showScreens(["planBearbeiten", "routineBearbeiten", "uebungen", "scheiben"], pages: 2)
    }

    func testWeitereBlaetter() { showScreens(["verwalten", "menge", "lebensmittel", "ziele", "mahlzeit", "barcode", "marker"], pages: 2) }

    /// Blätter, die sich nur über einen Knopf öffnen.
    func testBlaetterHinterKnoepfen() {
        var user = Bediener("heute")
        let month = Date().formatted(.dateTime.month(.wide).locale(Locale(identifier: "de_DE")))
        user.tap(month)
        user.settle(); user.photograph("kalender", in: self)
        user = Bediener("eintrag")
        for title in ["Gewicht", "Stimmung"] {
            user.tap(title); user.settle(); user.photograph("eintrag-\(title)", in: self); user.app.swipeDown(velocity: .fast); user.settle()
        }
        user = Bediener("verwalten")
        user.tap("Eigenen Eintrag anlegen"); user.settle(); user.photograph("eintrag-neu", in: self)
        user = Bediener("einstellungen")
        user.tap("Coach"); user.tap("Claude"); user.settle(); user.photograph("coach-claude", pages: 2, in: self)
    }

    /// Zeichnet die Widgets in echter Größe, ohne sie auf einen Home-Bildschirm zu legen.
    func testWidgets() throws {
        let full = StandEntry.sample(Date()), empty = StandEntry(date: Date(), snapshot: nil)
        for (name, stand) in [("voll", full), ("leer", empty)] {
            try draw("widgets-\(name)") {
                HStack {
                    self.home(170, .recovery) { EinWertView(entry: WertEntry(stand: stand, metric: .recovery)) }
                    self.home(170, .load) { EinWertView(entry: WertEntry(stand: stand, metric: .load)) }
                }
                self.home(364, .recovery) { DreiWerteView(stand: stand) }
                self.home(364, .energy) { EnergieView(entry: stand) }
                HStack {
                    self.home(170, .sleep) { NachtView(entry: stand) }
                    self.home(170, .sleep) { WasserView(entry: stand) }
                }
            }
            try draw("klein-\(name)") {
                HStack(spacing: 14) {
                    ForEach([Metric.recovery, .load, .sleep], id: \.self) { SperrRundView(entry: WertEntry(stand: stand, metric: $0)).frame(width: 72, height: 72).clipShape(.circle) }
                }
                SperrRechteckView(stand: stand).frame(width: 172, height: 76)
                Text("Uhr").font(.caption)
                HStack(spacing: 14) {
                    ForEach([Metric.recovery, .energy, .stress], id: \.self) { KomplikationRund(metric: $0, snapshot: stand.today).frame(width: 47, height: 47).clipShape(.circle) }
                }
                ForEach([Metric.recovery, .energy, .stress], id: \.self) { KomplikationRechteck(metric: $0, snapshot: stand.today).frame(width: 162, height: 69) }
            }
        }
    }

    private func home(_ width: CGFloat, _ metric: Metric, @ViewBuilder _ content: () -> some View) -> some View {
        content().padding(16).frame(width: width, height: 170).background { WidgetNight(color: metric.color) }.clipShape(.rect(cornerRadius: 26))
    }

    private func draw(_ name: String, @ViewBuilder _ content: @escaping () -> some View) throws {
        let renderer = ImageRenderer(content: VStack(spacing: 14) { content() }.padding(20).background(Color(white: 0.16)).environment(\.colorScheme, .dark))
        renderer.scale = 2
        let picture = XCTAttachment(image: try XCTUnwrap(renderer.uiImage, "\(name) lässt sich nicht zeichnen"), quality: .original)
        picture.name = name; picture.lifetime = .keepAlways
        add(picture)
    }
}
