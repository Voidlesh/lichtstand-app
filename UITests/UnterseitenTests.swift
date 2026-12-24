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
        showScreens(["planBearbeiten", "routineBearbeiten", "uebungen", "katalog", "scheiben"], pages: 2)
    }

    /// Eine Übung aus „Zuletzt benutzt“ steht auch unten in der ganzen Liste, ohne Lücke.
    func testUebungslisteOhneLuecken() {
        let user = Bediener("katalog")
        user.expect("Zuletzt benutzt"); user.settle()
        // „Bankdrücken“ steht auch unter „Zuletzt benutzt“ und liegt in der langen Liste weit unten.
        let next = user.element("Bankdrücken an der Multipresse", in: .button)
        for _ in 0..<25 where !(next.exists && next.isHittable) { user.app.swipeUp(velocity: .slow) }
        XCTAssertTrue(next.exists && next.isHittable, "Liste endet zu früh")
        let rows = user.app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Bankdrücken,")).allElementsBoundByIndex
        XCTAssertTrue(rows.contains { $0.isHittable }, "„Bankdrücken“ fehlt über „Bankdrücken an der Multipresse“")
    }

    func testWeitereBlaetter() { showScreens(["verwalten", "menge", "lebensmittel", "ziele", "mahlzeit", "gericht", "schaetzung", "barcode", "marker", "gemischt", "altersverlauf", "startEnde"], pages: 2) }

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
        user.tap("Assistent"); user.expect("Ohne Sprachmodell"); user.settle(); user.photograph("einstellungen-assistent", in: self)
    }

    /// Zeichnet die Widgets in echter Größe, ohne sie auf einen Home-Bildschirm zu legen.
    func testWidgets() throws {
        let full = StandEntry.sample(Date()), empty = StandEntry(date: Date(), snapshot: nil)
        var sample = full.snapshot
        sample?.isDemo = true
        let demo = StandEntry(date: full.date, snapshot: sample)
        for (name, stand) in [("voll", full), ("leer", empty), ("beispiel", demo)] {
            try draw("widgets-\(name)") {
                HStack {
                    self.home(170, .recovery) { EinWertView(entry: WertEntry(stand: stand, metric: .recovery)) }
                    self.home(170, .load) { EinWertView(entry: WertEntry(stand: stand, metric: .load)) }
                }
                self.home(364, .recovery) { DreiWerteView(stand: stand) }
                self.home(364, .energy) { EnergieView(entry: stand) }
                HStack {
                    self.home(170, .sleep, isNight: true) { NachtView(entry: stand) }
                    self.home(170, .stress) { WasserView(entry: stand) }
                }
                HStack {
                    self.home(170, .stress) { EinWertView(entry: WertEntry(stand: stand, metric: .stress)) }
                    self.home(170, .load) { TagesringeView(entry: stand) }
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

    /// Zeichnet die Live-Aktivität des Krafttrainings: in der Pause, beim Satz und am Ende.
    func testLiveAktivitaet() throws {
        let now = Date(), start = now.addingTimeInterval(-1500)
        let pause = KraftStand(exercise: "Schrägbankdrücken mit Kurzhanteln", set: 3, sets: 4, doneSets: 6, totalSets: 18, restStart: now, restEnd: now.addingTimeInterval(90))
        let lifting = KraftStand(exercise: "Kniebeuge", set: 1, sets: 3, doneSets: 7, totalSets: 18)
        let done = KraftStand(doneSets: 18, totalSets: 18)
        try draw("live-aktivitaet") {
            ForEach([pause, lifting, done], id: \.self) { stand in
                KraftAktivitaetAnsicht(title: "Ganzkörper A", start: start, stand: stand)
                    .frame(width: 364).background(Theme.page).clipShape(.rect(cornerRadius: 26))
                KraftKurz(stand: stand, isOver: false)
            }
            // Schlummernder und klingelnder Wecker
            ForEach([Date().addingTimeInterval(9 * 60), nil], id: \.self) { fires in
                WeckerAktivitaetAnsicht(fires: fires).frame(width: 364).background(Theme.page).clipShape(.rect(cornerRadius: 26))
            }
        }
    }

    private func home(_ width: CGFloat, _ metric: Metric, isNight: Bool = false, @ViewBuilder _ content: () -> some View) -> some View {
        content().padding(16).frame(width: width, height: 170)
            .background { if isNight { WidgetHimmel() } else { WidgetNight(color: metric.color) } }.clipShape(.rect(cornerRadius: 26))
    }

    private func draw(_ name: String, @ViewBuilder _ content: @escaping () -> some View) throws {
        let renderer = ImageRenderer(content: VStack(spacing: 14) { content() }.padding(20).background(Color(white: 0.16)).environment(\.colorScheme, .dark))
        renderer.scale = 2
        let picture = XCTAttachment(image: try XCTUnwrap(renderer.uiImage, "\(name) lässt sich nicht zeichnen"), quality: .original)
        picture.name = name; picture.lifetime = .keepAlways
        add(picture)
    }
}
