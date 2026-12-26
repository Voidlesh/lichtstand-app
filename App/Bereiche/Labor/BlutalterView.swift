import LichtstandKit
import LichtstandUI
import SwiftUI

/// Texte und Zahlen zum Alter aus Blutwerten. Alles neutral: weder Lob noch Warnung.
private enum Blutalter {
    static func figure(_ value: Double) -> String { Format.number(value, digits: 1) }
    static func distance(_ delta: Double) -> String { "\(Format.number(abs(delta), digits: 1)) \(delta < 0 ? "darunter" : "darüber")" }
    static let source = "Quelle: „An epigenetic biomarker of aging for lifespan and healthspan“, Aging 2018, 10(4), 573–591, DOI 10.18632/aging.101414. Gleichung nach PLoS Medicine 2018, DOI 10.1371/journal.pmed.1002718, mit Korrektur DOI 10.1371/journal.pmed.1002760."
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
            RingKapsel(symbol: "testtube.2", parts: [IconRing.Part(Theme.textSoft, 1)], color: Theme.textSoft, title: "Alter aus Blutwerten",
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
                Button(ganz: "Fehlende eintragen") {
                    let wanted = PhenoAge.markerIDs.filter { id in LabCatalog.find(id).map { (names + inexact).contains($0.name) } ?? false }
                    entry = Missing(day: day, markers: wanted)
                }
                .buttonStyle(.glass).controlSize(.large)
            }
            .sheet(item: $entry) { LaborEintragView(day: $0.day, markers: $0.markers) }
        case .check(let day, let names):
            card(check(day, names)) { EmptyView() }
        case .noBirthDate:
            card("Dafür braucht Lichtstand dein Geburtsdatum.") {
                NavigationLink { ProfilView() } label: { Text.ganz("Profil öffnen") }.buttonStyle(.glass).controlSize(.large)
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
                Image(systemName: "testtube.2").foregroundStyle(Theme.accent).accessibilityHidden(true)
                Text.ganz("Alter aus Blutwerten").foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            }
            .font(.headline)
            Text.ganz(text).font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            action()
        }
        .glassCard()
    }

    private func check(_ day: DayKey, _ names: [String]) -> String {
        let date = LaborFormat.day(day), list = names.joined(separator: ", ")
        if names.isEmpty { return "Die neun Werte vom \(date) ergeben zusammen ein Ergebnis außerhalb dessen, wofür die Formel gedacht ist. Prüfe Zahlen und Einheiten." }
        return names.count == 1 ? "Am \(date) passt ein Wert nicht zur Formel: \(list). Prüfe Zahl und Einheit."
            : "Am \(date) passen diese Werte nicht zur Formel: \(list). Prüfe Zahlen und Einheiten."
    }

    /// Name wie in der App, dazu das Kürzel vom Befund. „Glukose, nüchtern“ läse sich in der Aufzählung wie zwei Werte.
    private func printed(_ name: String) -> String {
        let code = LabCatalog.all.first { $0.name == name }?.printedCode
        return [name.replacingOccurrences(of: ", nüchtern", with: "\u{a0}(nüchtern)"), code].compactMap { $0 }.joined(separator: "\u{a0}· ")
    }

    private func missing(_ day: DayKey, _ names: [String], _ inexact: [String]) -> String {
        let count = PhenoAge.markerIDs.count - names.count - inexact.count
        var text = "Am \(LaborFormat.day(day)) sind \(count) von \(PhenoAge.markerIDs.count) Werten da."
        if !names.isEmpty { text += " Es fehlen: \(names.map(printed).joined(separator: ", ")). Alle neun müssen von derselben Blutabnahme sein." }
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
                        EmptyNote(symbol: "testtube.2", title: "Noch kein Ergebnis", text: "Dafür braucht es neun Werte von derselben Blutabnahme. Trag sie aus deinem Befund ein.")
                    }
                }
                Text.ganz("Keine Diagnose. Fragen zu deinen Werten beantwortet deine Ärztin oder dein Arzt.")
                    .font(.footnote).foregroundStyle(Theme.textFaint).fixedSize(horizontal: false, vertical: true).padding(.horizontal, Theme.Space.xs)
            }
            .padding(Theme.Space.l)
        }
        .pageBackground(Theme.accent)
        .navigationTitle("Alter aus Blutwerten").navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func content(_ report: PhenoAgeReport, earlier: [PhenoAgeReport]) -> some View {
        BiomarkerKopf(symbol: "testtube.2", ring: [IconRing.Part(Theme.textSoft, 1)], title: Blutalter.figure(report.value),
                      note: "nach Blutwerten vom \(LaborFormat.day(report.day))", color: Theme.text)
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            ValueLine("Kalenderalter an dem Tag", Blutalter.figure(report.age))
            Divider().overlay(Theme.line)
            ValueLine("Unterschied", Blutalter.difference(report.delta))
            Divider().overlay(Theme.line)
            ValueLine("Üblich zwischen \(report.ageGroup.replacingOccurrences(of: " bis ", with: " und ")) Jahren",
                      "\(Blutalter.distance(report.usualLow)) bis \(Blutalter.distance(report.usualHigh)) (Jahre)")
        }
        .font(.subheadline.weight(.medium)).glassCard()
        if let note = note(report) {
            Text.ganz(note).font(.subheadline).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true).glassCard()
        }
        Text.ganz("Der Wert liegt bei den meisten Menschen unter ihrem Kalenderalter. Aussagekräftiger als eine einzelne Zahl ist, wie sie sich über mehrere Blutabnahmen entwickelt.")
            .font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
        if !earlier.isEmpty {
            SectionHeader("Frühere Ergebnisse")
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                ForEach(earlier, id: \.day) { old in
                    ValueLine(LaborFormat.dayWithYear(old.day), "\(Blutalter.figure(old.value)) · \(Blutalter.difference(old.delta))")
                }
            }
            .font(.subheadline.weight(.medium)).glassCard()
        }
        nine(on: report.day)
        SectionHeader("Was dahintersteckt")
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text.ganz(Blutalter.formula).font(.subheadline)
            Text.ganz(Blutalter.source).font(.footnote)
        }
        .foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true).glassCard()
    }

    /// Sagt dazu, wenn die Zahl nicht mehr den Stand zeigt.
    private func note(_ report: PhenoAgeReport) -> String? {
        if let newer = report.newerDraw {
            return "Vom \(LaborFormat.day(newer)) sind nicht alle neun Werte da. Diese Zahl stammt von der Abnahme davor."
        }
        return DayKey.today.start().timeIntervalSince(report.day.start()) > 365 * 86_400 ? "Diese Blutabnahme ist über ein Jahr alt." : nil
    }

    @ViewBuilder private func nine(on day: DayKey) -> some View {
        let results = PhenoAge.markerIDs.compactMap { id in model.data.labResults.first { $0.markerID == id && $0.day == day } }
        SectionHeader("Diese neun Werte zählen")
        VStack(spacing: 0) {
            ForEach(results) { result in
                NavigationLink { LaborWertView(result.markerID) } label: { LaborZeile(name: LabCatalog.find(result.markerID)?.name ?? "", result: result, code: LabCatalog.find(result.markerID).flatMap(\.printedCode)) }
                    .buttonStyle(.card)
                if result.id != results.last?.id { Divider().overlay(Theme.line).padding(.leading, Theme.Space.l) }
            }
        }
        .padding(.vertical, 6).glassCard(padding: 0)
    }
}
