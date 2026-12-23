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

    /// Berichtigt die Einheit eines eigenen Werts, auch an seinen Einträgen. Gerechnet wird dabei nichts.
    func changeLabUnit(_ id: String, to unit: String) {
        update(\.labMarkers, recompute: false) { list in
            guard let index = list.firstIndex(where: { $0.id == id }) else { return }
            list[index].units = [LabUnit(unit)]
        }
        update(\.labResults, recompute: false) { list in
            for index in list.indices where list[index].markerID == id { list[index].unit = unit }
        }
    }

    func renameLabMarker(_ id: String, to name: String) {
        let unit = lastLab(id)?.unit ?? ""
        update(\.labMarkers, recompute: false) { list in
            // Fehlt der Wert zu seinen Einträgen, entsteht er hier neu.
            guard let index = list.firstIndex(where: { $0.id == id }) else {
                var lost = LabMarker.unknown(id: id, unit: unit)
                lost.name = name; lost.short = name
                list.append(lost); return
            }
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
    static func day(_ day: DayKey) -> String { day.year == DayKey.today.year ? joined(KoerperText.date(day)) : dayWithYear(day) }
    static func dayWithYear(_ day: DayKey) -> String { joined(day.start().formatted(Date.FormatStyle(locale: KoerperText.german).day().month(.wide).year())) }
    static func shortDay(_ day: DayKey) -> String {
        joined(day.year == DayKey.today.year ? KoerperText.shortDate(day)
               : day.start().formatted(Date.FormatStyle(locale: KoerperText.german).day().month(.abbreviated).year(.twoDigits)))
    }
    /// „3. Dezember“ wird nicht nach dem Punkt getrennt.
    private static func joined(_ date: String) -> String { date.replacingOccurrences(of: ". ", with: ".\u{a0}") }
    /// Kürzel, wie es auf dem Befund steht, wenn es nicht schon im Namen steckt.
    static func code(_ marker: LabMarker) -> String? { marker.isOwn || marker.name.localizedCaseInsensitiveContains(marker.short) ? nil : marker.short }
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
    var code: String? = nil
    var points: [Double] = [], band: ClosedRange<Double>? = nil, limits: [Double] = []
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 1) {
                Text([name, code].compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
                figure.font(.headline.monospacedDigit()).foregroundStyle(Theme.text).lineLimit(typeSize.isAccessibilitySize ? 3 : 1).minimumScaleFactor(0.7)
                LaborLage(result)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if points.count > 1, !typeSize.isAccessibilitySize {
                Sparkline(points.map { $0 }, band: band, limits: limits, color: Theme.accent).frame(width: 92, height: 34)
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
                RingKapsel(symbol: "testtube.2", parts: ring(entries), color: Theme.accent, title: title(entries),
                           text: "Zuletzt am \(LaborFormat.day(entries.map(\.latest.day).max() ?? .today))", textColor: Theme.textSoft)
            }
            .buttonStyle(.card)
        }
        if case .ready(let reports) = model.phenoAge, let newest = reports.first { BlutalterKapsel(report: newest) }
    }

    /// Ohne Farbe erkennbar, ob etwas außerhalb liegt.
    private func title(_ entries: [LabEntry]) -> String {
        let outside = LabHistory.summary(entries).outside
        return LaborFormat.count(entries.count) + (outside > 0 ? ", \(outside) außerhalb" : "")
    }

    /// Ringstücke nach dem letzten Stand jedes Werts.
    private func ring(_ entries: [LabEntry]) -> [IconRing.Part] {
        let positions = entries.map(\.latest.position)
        let counts = [(Theme.accent, positions.filter { $0 == .within }.count), (Theme.attention, positions.filter { $0 == .above || $0 == .below }.count),
                      (Theme.textSoft, positions.filter { $0 == nil }.count)]
        return counts.filter { $0.1 > 0 }.map { IconRing.Part($0.0, Double($0.1) / Double(entries.count)) }
    }
}
