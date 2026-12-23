import LichtstandKit
import LichtstandUI
import SwiftUI

/// Texte und Zahlen zum Alter aus Blutwerten. Alles neutral: weder Lob noch Warnung.
private enum Blutalter {
    static func figure(_ value: Double) -> String { Format.number(value, digits: 1) }
    static func distance(_ delta: Double) -> String { "\(Format.number(abs(delta), digits: 1)) \(delta < 0 ? "darunter" : "darüber")" }
    static func difference(_ delta: Double) -> String {
        abs(delta) < 0.5 ? "fast gleich" : "\(KoerperText.years(delta)) \(delta < 0 ? "darunter" : "darüber")"
    }
    static let formula = "Die Formel heißt PhenoAge. Forschende haben 2018 an Blutwerten vieler Erwachsener in den USA untersucht, welche Werte mit der Sterblichkeit zusammenhängen, und daraus ein Alter berechnet. Sie beschreibt Gruppen und sagt nichts Sicheres über dich. Ein Infekt, Medikamente oder hartes Training kurz vor der Blutabnahme verändern sie. Mit deinem biologischen Alter aus den Alltagswerten hat sie nichts zu tun, die beiden Zahlen darfst du nicht miteinander verrechnen."
}

/// Kapsel zum neuesten Ergebnis, auf der Seite Biologie und in der Übersicht.
struct BlutalterKapsel: View {
    let report: PhenoAgeReport

    var body: some View {
        NavigationLink { BlutalterView() } label: {
            RingKapsel(symbol: "hourglass", parts: [IconRing.Part(Theme.accent, 1)], color: Theme.accent, title: "Alter aus Blutwerten",
                       text: "\(Blutalter.figure(report.value)) am \(LaborFormat.day(report.day))", textColor: Theme.textSoft)
        }
        .buttonStyle(.card)
    }
}

/// Karte der Übersicht: das Ergebnis oder was dafür noch fehlt.
struct BlutalterKarte: View {
    @Environment(AppModel.self) private var model
    @State private var entry: Missing?

    private struct Missing: Identifiable {
        let day: DayKey, markers: [String]
        var id: Int { day.id }
    }

    var body: some View {
        switch model.phenoAge {
        case .ready(let reports):
            if let newest = reports.first { BlutalterKapsel(report: newest) }
        case .missing(let day, let names, let inexact):
            card(missing(day, names, inexact)) {
                Button("Fehlende eintragen") {
                    let wanted = PhenoAge.markerIDs.filter { id in LabCatalog.find(id).map { (names + inexact).contains($0.name) } ?? false }
                    entry = Missing(day: day, markers: wanted)
                }
                .buttonStyle(.glass).controlSize(.large)
            }
            .sheet(item: $entry) { LaborEintragView(day: $0.day, markers: $0.markers) }
        case .noBirthDate:
            card("Dafür braucht Lichtstand dein Geburtsdatum.") {
                NavigationLink("Profil öffnen") { ProfilView() }.buttonStyle(.glass).controlSize(.large)
            }
        case .outOfAge:
            card("Die Formel ist für 20 bis 84 Jahre geprüft.") { EmptyView() }
        case .none:
            EmptyView()
        }
    }

    private func card(_ text: String, @ViewBuilder action: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(spacing: Theme.Space.s) {
                Image(systemName: "hourglass").foregroundStyle(Theme.accent).accessibilityHidden(true)
                Text("Alter aus Blutwerten").foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            }
            .font(.headline)
            Text(text).font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            action()
        }
        .glassCard()
    }

    private func missing(_ day: DayKey, _ names: [String], _ inexact: [String]) -> String {
        let count = PhenoAge.markerIDs.count - names.count - inexact.count
        var text = "Am \(LaborFormat.day(day)) sind \(count) von \(PhenoAge.markerIDs.count) Werten da."
        if !names.isEmpty { text += " Es fehlen: \(names.joined(separator: ", "))." }
        for name in inexact {
            let marker = LabCatalog.all.first { $0.name == name }
            let sign = model.data.labResults.first { $0.day == day && $0.markerID == marker?.id }?.bound.sign ?? "<"
            text += " \(name) steht mit „\(sign)“ im Befund, gebraucht wird die genaue Zahl."
        }
        return text
    }
}

/// Seite zum Alter aus Blutwerten.
struct BlutalterView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                if case .ready(let reports) = model.phenoAge, let newest = reports.first {
                    content(newest, earlier: Array(reports.dropFirst()))
                } else {
                    BlutalterKarte()
                    if model.phenoAge == PhenoAgeState.none {
                        EmptyNote(symbol: "hourglass", title: "Noch kein Ergebnis", text: "Dafür braucht es neun Werte von derselben Blutabnahme. Trag sie aus deinem Befund ein.")
                    }
                }
                Text("Keine Diagnose. Fragen zu deinen Werten beantwortet deine Ärztin oder dein Arzt.")
                    .font(.footnote).foregroundStyle(Theme.textFaint).fixedSize(horizontal: false, vertical: true).padding(.horizontal, Theme.Space.xs)
            }
            .padding(Theme.Space.l)
        }
        .pageBackground(Theme.accent)
        .navigationTitle("Alter aus Blutwerten").navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func content(_ report: PhenoAgeReport, earlier: [PhenoAgeReport]) -> some View {
        BiomarkerKopf(symbol: "hourglass", ring: [IconRing.Part(Theme.accent, 1)], title: Blutalter.figure(report.value),
                      note: "nach Blutwerten vom \(LaborFormat.day(report.day))", color: Theme.text)
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            ValueLine("Kalenderalter an dem Tag", Blutalter.figure(report.age))
            Divider().overlay(Theme.line)
            ValueLine("Unterschied", Blutalter.difference(report.delta))
            Divider().overlay(Theme.line)
            ValueLine("Üblich zwischen \(report.ageGroup.replacingOccurrences(of: " bis ", with: " und ")) Jahren",
                      "\(Blutalter.distance(report.usualLow)) bis \(Blutalter.distance(report.usualHigh))")
        }
        .font(.subheadline.weight(.medium)).glassCard()
        Text("Der Wert liegt bei den meisten Menschen unter ihrem Kalenderalter. Aussagekräftiger als eine einzelne Zahl ist, wie sie sich über mehrere Blutabnahmen entwickelt.")
            .font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
        nine(on: report.day)
        if !earlier.isEmpty {
            SectionHeader("Frühere Ergebnisse")
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                ForEach(earlier, id: \.day) { ValueLine(LaborFormat.dayWithYear($0.day), Blutalter.figure($0.value)) }
            }
            .font(.subheadline.weight(.medium)).glassCard()
        }
        SectionHeader("Was dahintersteckt")
        Text(Blutalter.formula).font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true).glassCard()
    }

    @ViewBuilder private func nine(on day: DayKey) -> some View {
        let results = PhenoAge.markerIDs.compactMap { id in model.data.labResults.first { $0.markerID == id && $0.day == day } }
        SectionHeader("Diese neun Werte zählen")
        VStack(spacing: 0) {
            ForEach(results) { result in
                NavigationLink { LaborWertView(result.markerID) } label: { LaborZeile(name: LabCatalog.find(result.markerID)?.name ?? "", result: result) }
                    .buttonStyle(.card)
                if result.id != results.last?.id { Divider().overlay(Theme.line).padding(.leading, Theme.Space.l) }
            }
        }
        .padding(.vertical, 6).glassCard(padding: 0)
    }
}
