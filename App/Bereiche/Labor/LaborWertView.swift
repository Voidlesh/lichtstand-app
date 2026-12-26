import Charts
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Ein Laborwert: letzter Stand, Verlauf mit dem Bereich je Befund und alle Einträge.
struct LaborWertView: View {
    let markerID: String
    /// Nur für Bilder: der vorletzte Punkt ist schon gewählt, als läge ein Finger darauf.
    private var preselects = false

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var edited: LabResult?
    @State private var asksDelete = false
    @State private var isRenaming = false
    @State private var newName = ""
    @State private var isChangingUnit = false
    @State private var newUnit = ""

    init(_ markerID: String, preselects: Bool = false) { self.markerID = markerID; self.preselects = preselects }

    var body: some View {
        let entry = model.labEntries.first { $0.id == markerID }
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                if let entry {
                    content(entry)
                } else {
                    EmptyNote(symbol: "testtube.2", title: "Keine Einträge mehr", text: "Zu diesem Wert ist nichts gespeichert. Trag ihn über „Befund eintragen“ wieder ein.")
                }
            }
            .padding(Theme.Space.l)
        }
        .pageBackground(Theme.accent)
        .navigationTitle(entry?.marker.name ?? "Laborwert").navigationSubtitle(entry?.marker.printedCode ?? "").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let entry, entry.marker.isOwn {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Mehr", systemImage: "ellipsis") {
                        Button("Umbenennen", systemImage: "pencil") { newName = entry.marker.name; isRenaming = true }
                        Button("Einheit ändern", systemImage: "ruler") { newUnit = entry.latest.unit; isChangingUnit = true }
                        Button("Wert löschen", systemImage: "trash", role: .destructive) { asksDelete = true }
                    }
                }
            }
        }
        .sheet(item: $edited) { result in
            if let entry { LaborAendern(result: result, marker: entry.marker) }
        }
        .rueckfrage("Umbenennen", isPresented: $isRenaming) {
            TextField(leise: "Name", text: $newName)
            Button("Abbrechen", role: .cancel) { isRenaming = false }
            Button("Sichern") { rename() }
        } message: { Text("1 bis 40 Zeichen, noch nicht vergeben.") }
        .rueckfrage("Einheit ändern", isPresented: $isChangingUnit) {
            TextField(leise: "Einheit", text: $newUnit).textInputAutocapitalization(.never)
            Button("Abbrechen", role: .cancel) { isChangingUnit = false }
            Button("Sichern") {
                let unit = newUnit.trimmingCharacters(in: .whitespacesAndNewlines)
                if (1...20).contains(unit.count) { model.changeLabUnit(markerID, to: unit) } else { model.notice = "Die Einheit braucht 1 bis 20 Zeichen." }
            }
        } message: { Text("Zum Berichtigen eines Tippfehlers. Die Zahlen bleiben, wie sie sind.") }
        .confirmationDialog(entry.map(deleteQuestion) ?? "Wert löschen?", isPresented: $asksDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { model.deleteLabMarker(markerID); dismiss() }
        }
        // Mit dem letzten Eintrag schließt sich die Seite.
        .onChange(of: entry == nil) { _, isGone in if isGone { dismiss() } }
    }

    private func deleteQuestion(_ entry: LabEntry) -> String {
        let count = entry.results.count
        let entries = count == 1 ? "den Eintrag" : "alle \(count) Einträge"
        return "„\(entry.marker.name)“ und \(entries) löschen?"
    }

    private func rename() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let taken = model.labMarkers.contains { $0.id != markerID && $0.name.caseInsensitiveCompare(name) == .orderedSame }
        if (1...40).contains(name.count), !taken { model.renameLabMarker(markerID, to: name) }
        else { model.notice = taken ? "Den Wert gibt es schon." : "Der Name braucht 1 bis 40 Zeichen." }
    }

    @ViewBuilder private func content(_ entry: LabEntry) -> some View {
        LaborDiagramm(entry: entry, touched: preselects ? entry.points.dropLast().last?.date : nil)
        if let position = entry.latest.position, position != .within {
            ZeichenReihe {
                Image(systemName: "stethoscope").font(.title3).foregroundStyle(Theme.textSoft).accessibilityHidden(true)
            } content: {
                Text.ganz("Dein letzter Wert liegt außerhalb des Bereichs aus deinem Befund. Was das für dich bedeutet, kann dir nur deine Ärztin oder dein Arzt sagen.")
                    .font(.subheadline).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            }
            .glassCard()
        }
        SectionHeader("Alle Einträge")
        VStack(spacing: Theme.Space.s) {
            ForEach(entry.results) { result in
                Button { edited = result } label: { row(result, entry) }.buttonStyle(.card)
            }
        }
        if !entry.marker.note.isEmpty {
            SectionHeader("Was ist das?")
            Text.ganz(entry.marker.note).font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true).glassCard()
        }
    }

    private func row(_ result: LabResult, _ entry: LabEntry) -> some View {
        HStack(spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz(LaborFormat.dayWithYear(result.day)).font(.footnote).foregroundStyle(Theme.textSoft)
                Text.ganz("\(LabText.value(result))\(typeSize.isAccessibilitySize ? "\u{a0}" : " ")\(result.unit)").font(.headline.monospacedDigit()).foregroundStyle(Theme.text)
                if let other = entry.marker.convert(result.value, from: result.unit, to: entry.latest.unit), other != result.value {
                    Text.ganz("= \(result.bound.sign)\(LabText.converted(other)) \(entry.latest.unit)").font(.footnote).foregroundStyle(Theme.textSoft)
                }
                LaborLage(result)
                if let range = LabText.range(low: result.rangeLow, high: result.rangeHigh) {
                    Text.ganz("Bereich \(range)\u{a0}\(result.unit)").font(.footnote).foregroundStyle(Theme.textSoft)
                }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            ArrowBox()
        }
        .rowCard().accessibilityElement(children: .combine).accessibilityHint("Eintrag ändern")
    }
}

/// Großer Wert und Diagramm. Jeder Wert steht vor dem Bereich seines eigenen Befunds, nie vor dem neuesten.
private struct LaborDiagramm: View {
    let entry: LabEntry
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var touched: Date?

    init(entry: LabEntry, touched: Date?) { self.entry = entry; _touched = State(initialValue: touched) }

    private var unit: String { entry.latest.unit }
    private var selected: LabPoint? {
        guard let touched else { return nil }
        return entry.points.min { abs($0.date.timeIntervalSince(touched)) < abs($1.date.timeIntervalSince(touched)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            header
            if entry.points.count > 1 {
                chart.frame(height: 230)
                legend
            } else {
                Text.ganz("Ab zwei Einträgen siehst du hier den Verlauf.").font(.subheadline).foregroundStyle(Theme.textSoft)
                    .fixedSize(horizontal: false, vertical: true).glassCard()
            }
        }
    }

    // MARK: Kopf

    private var header: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.s)) : AnyLayout(HStackLayout(alignment: .bottom, spacing: Theme.Space.m))
        let point = selected ?? entry.points.last
        let result = entry.results.first { $0.id == point?.id } ?? entry.latest
        return layout {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text.ganz(figure(result, point)).scaledFigure(32, relativeTo: .largeTitle).foregroundStyle(Theme.text)
                    Text.ganz(unit).font(.title3.weight(.semibold)).foregroundStyle(Theme.textSoft)
                }
                .lineLimit(1).minimumScaleFactor(0.5)
                Text.ganz(LaborFormat.dayWithYear(result.day)).font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft)
            }
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                LaborLage(result)
                if let point, let range = rangeText(point, result) { Text.ganz("Bereich \(range)").font(.footnote.weight(.medium)).foregroundStyle(Theme.textSoft) }
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// Wie eingetippt, wenn die Einheit passt, sonst umgerechnet.
    private func figure(_ result: LabResult, _ point: LabPoint?) -> String {
        guard let point, point.value != result.value else { return LabText.value(result) }
        return result.bound.sign + LabText.converted(point.value)
    }

    private func rangeText(_ point: LabPoint, _ result: LabResult) -> String? {
        if point.low == result.rangeLow, point.high == result.rangeHigh { return LabText.range(low: point.low, high: point.high) }
        switch (point.low.map(LabText.converted), point.high.map(LabText.converted)) {
        case let (low?, high?): return "\(low) bis \(high)"
        case let (nil, high?): return "bis \(high)"
        case let (low?, nil): return "ab \(low)"
        default: return nil
        }
    }

    // MARK: Diagramm

    /// Erster bis letzter Eintrag, mindestens 30 Tage.
    private var period: ClosedRange<Date> {
        let dates = entry.points.map(\.date)
        let end = dates.last ?? Date()
        let start = min(dates.first ?? end, end.addingTimeInterval(-30 * 86_400))
        return start...end
    }

    /// Rechts etwas Luft vor der Achse, ohne dass eine Beschriftung in die Zukunft rückt.
    private var scale: ClosedRange<Date> { period.lowerBound...period.upperBound.addingTimeInterval(period.upperBound.timeIntervalSince(period.lowerBound) * 0.05) }

    private var bounds: ClosedRange<Double> {
        let all = entry.points.flatMap { [$0.value, $0.low, $0.high].compactMap { $0 } }
        let low = all.min() ?? 0, high = all.max() ?? 1
        let room = max((high - low) * 0.15, abs(high) * 0.04, 0.05)
        return max(0, low - room)...(high + room)
    }

    /// Offene Seiten reichen bis zum Rand, eine Linie bekommt nur, was im Befund steht.
    private var bands: [LabBand] { LabHistory.bands(entry.points, in: scale) }

    private var chart: some View {
        Chart {
            ForEach(bands) { band in
                RectangleMark(xStart: .value("Von", band.from), xEnd: .value("Bis", band.to), yStart: .value("Unten", band.low ?? bounds.lowerBound), yEnd: .value("Oben", band.high ?? bounds.upperBound))
                    .foregroundStyle(Theme.accent.opacity(0.12))
                ForEach([band.low, band.high].compactMap { $0 }, id: \.self) { edge in
                    RuleMark(xStart: .value("Von", band.from), xEnd: .value("Bis", band.to), y: .value("Grenze", edge))
                        .lineStyle(StrokeStyle(lineWidth: 1)).foregroundStyle(Theme.accent.opacity(0.75))
                }
            }
            ForEach(entry.points) { point in
                LineMark(x: .value("Tag", point.date), y: .value(entry.marker.name, point.value))
                    .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)).foregroundStyle(Theme.accent)
            }
            ForEach(entry.points) { point in
                PointMark(x: .value("Tag", point.date), y: .value(entry.marker.name, point.value)).symbol { HohlerPunkt(color: Theme.accent) }
            }
            if let selected {
                RuleMark(x: .value("Auswahl", selected.date)).lineStyle(StrokeStyle(lineWidth: 1)).foregroundStyle(Theme.textSoft)
                PointMark(x: .value("Auswahl", selected.date), y: .value("Wert", selected.value)).symbolSize(70).foregroundStyle(Theme.text)
            }
        }
        .chartYScale(domain: bounds)
        .chartXSelection(value: $touched)
        .dateAxis(period, scale: scale)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(Theme.line)
                AxisValueLabel {
                    if let number = value.as(Double.self) { Text.ganz(LabText.converted(number)).foregroundStyle(Theme.textFaint) }
                }
            }
        }
        .chartLegend(.hidden)
        .sensoryFeedback(.selection, trigger: selected?.day)
        .accessibilityLabel("Verlauf \(entry.marker.name)")
        .accessibilityValue(spoken)
    }

    private var spoken: String {
        entry.results.reversed().map { "\(LaborFormat.dayWithYear($0.day)): \(LabText.value($0)) \($0.unit)" }.joined(separator: ", ")
    }

    @ViewBuilder private var legend: some View {
        let isMixed = entry.results.contains { entry.marker.convert($0.value, from: $0.unit, to: unit) != $0.value }
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            if !bands.isEmpty {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3).fill(Theme.accent.opacity(0.12)).strokeBorder(Theme.accent.opacity(0.75), lineWidth: 1).frame(width: 16, height: 10)
                    Text.ganz("Bereich laut Befund")
                }
                    .accessibilityHidden(true)
            }
            if isMixed { Text.ganz("Alles umgerechnet in \(unit).") }
        }
        .font(.caption).foregroundStyle(Theme.textSoft)
    }
}
