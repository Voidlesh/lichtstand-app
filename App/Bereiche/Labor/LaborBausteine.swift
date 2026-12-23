import LichtstandKit
import LichtstandUI
import SwiftUI

/// Gemeinsames der Laborwerte: Zugriff auf die Daten, Lage eines Werts, Zeilen und der Abschnitt auf der Seite Biologie.
extension AppModel {
    var labMarkers: [LabMarker] { LabCatalog.all + data.labMarkers }
    var labEntries: [LabEntry] { LabHistory.entries(data.labResults, own: data.labMarkers) }
    var phenoAge: PhenoAgeState { PhenoAge.state(data.labResults, birthDate: data.profile.birthDate) }

    func saveLab(_ results: [LabResult]) { update(\.labResults, recompute: false) { $0.save(results) } }
    func deleteLab(_ id: UUID) { update(\.labResults, recompute: false) { $0.removeAll { $0.id == id } } }
    func addLabMarker(_ marker: LabMarker) { update(\.labMarkers, recompute: false) { $0.append(marker) } }

    func renameLabMarker(_ id: String, to name: String) {
        update(\.labMarkers, recompute: false) { list in
            guard let index = list.firstIndex(where: { $0.id == id }) else { return }
            list[index].name = name; list[index].short = name
        }
    }

    /// Löscht den eigenen Wert mit allen Einträgen.
    func deleteLabMarker(_ id: String) {
        update(\.labResults, recompute: false) { $0.removeAll { $0.markerID == id } }
        update(\.labMarkers, recompute: false) { $0.removeAll { $0.id == id } }
    }
}

enum LaborFormat {
    /// „3. Dezember“, in einem anderen Jahr mit Jahr.
    static func day(_ day: DayKey) -> String { day.year == DayKey.today.year ? KoerperText.date(day) : dayWithYear(day) }
    static func dayWithYear(_ day: DayKey) -> String { day.start().formatted(Date.FormatStyle(locale: KoerperText.german).day().month(.wide).year()) }
    static func shortDay(_ day: DayKey) -> String { day.year == DayKey.today.year ? KoerperText.shortDate(day) : dayWithYear(day) }
    static func count(_ values: Int) -> String { values == 1 ? "1 Wert" : "\(values) Werte" }
}

/// Lage eines Werts zum Bereich aus dem Befund, an allen Stellen gleich. Nie Rot, nie Warndreieck.
struct LaborLage: View {
    let position: LabPosition?, hasRange: Bool

    init(_ position: LabPosition?, hasRange: Bool) { self.position = position; self.hasRange = hasRange }
    init(_ result: LabResult) { self.init(result.position, hasRange: result.hasRange) }

    var body: some View {
        switch position {
        case .within: StandingLabel("Im Bereich", .good)
        case .above: outside("arrow.up", "Über dem Bereich")
        case .below: outside("arrow.down", "Unter dem Bereich")
        case nil: Text(hasRange ? "Nicht eindeutig" : "Ohne Bereich").font(.footnote.weight(.semibold)).foregroundStyle(Theme.textSoft)
        }
    }

    private func outside(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).imageScale(.small).accessibilityHidden(true)
            Text(text)
        }
        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.attention)
    }
}

/// Eine Zeile der Übersicht: Name, letzter Wert, Lage und kleine Kurve.
struct LaborZeile: View {
    let name: String, result: LabResult
    var points: [Double] = [], band: ClosedRange<Double>? = nil
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
                figure.font(.headline.monospacedDigit()).foregroundStyle(Theme.text).lineLimit(typeSize.isAccessibilitySize ? 3 : 1).minimumScaleFactor(0.7)
                LaborLage(result)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if points.count > 1, !typeSize.isAccessibilitySize {
                Sparkline(points.map { $0 }, band: band, color: Theme.accent).frame(width: 92, height: 34)
            }
            Image(systemName: "arrow.right").font(.footnote.weight(.medium)).foregroundStyle(Theme.textFaint).accessibilityHidden(true)
        }
        .padding(.horizontal, Theme.Space.l).padding(.vertical, Theme.Space.s).frame(minHeight: 58).contentShape(.rect).accessibilityElement(children: .combine)
    }

    private var figure: Text {
        Text("\(LabText.value(result)) \(result.unit) \(Text(LaborFormat.shortDay(result.day)).font(.footnote).foregroundStyle(Theme.textSoft))")
    }
}

/// Abschnitt der Seite Biologie: Einstieg zu den Laborwerten und zum Alter aus Blutwerten.
struct LaborAbschnitt: View {
    @Environment(AppModel.self) private var model
    @State private var enters = false

    var body: some View {
        let entries = model.labEntries
        SectionHeader("Laborwerte") {
            Button { enters = true } label: { LinkText("Eintragen") }.accessibilityLabel("Befund eintragen")
        }
        .padding(.top, Theme.Space.l)
        .sheet(isPresented: $enters) { LaborEintragView() }
        if entries.isEmpty {
            NavigationLink { LaborwerteView() } label: {
                HStack(spacing: Theme.Space.m) {
                    Text("Blutwerte aus deinem Befund").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    ArrowBox()
                }
                .rowCard()
            }
            .buttonStyle(.card)
        } else {
            NavigationLink { LaborwerteView() } label: {
                RingKapsel(symbol: "testtube.2", parts: ring(entries), color: Theme.accent, title: LaborFormat.count(entries.count),
                           text: "Zuletzt am \(LaborFormat.day(entries.map(\.latest.day).max() ?? .today))", textColor: Theme.textSoft)
            }
            .buttonStyle(.card)
        }
        if case .ready(let reports) = model.phenoAge, let newest = reports.first { BlutalterKapsel(report: newest) }
    }

    /// Ringstücke nach dem letzten Stand jedes Werts.
    private func ring(_ entries: [LabEntry]) -> [IconRing.Part] {
        let positions = entries.map(\.latest.position)
        let counts = [(Theme.accent, positions.filter { $0 == .within }.count), (Theme.attention, positions.filter { $0 == .above || $0 == .below }.count),
                      (Theme.textSoft, positions.filter { $0 == nil }.count)]
        return counts.filter { $0.1 > 0 }.map { IconRing.Part($0.0, Double($0.1) / Double(entries.count)) }
    }
}
