import LichtstandKit
import LichtstandUI
import SwiftUI

/// Kopf der Zyklusseite wie im Journal: Titel, Monat und seitlich blätterbare Monate auf abgesetzter Fläche.
struct ZyklusKalender: View {
    let report: CycleReport
    @Binding var selected: DayKey
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visibleMonth: DayKey?
    /// Höhe der Zahl eines Tages; die Zeile wächst mit der Schrift.
    @ScaledMetric(relativeTo: .footnote) private var numberHeight = 18.0
    private var rowHeight: CGFloat { numberHeight + 44 }

    private static let weekdays = ["Mo.", "Di.", "Mi.", "Do.", "Fr.", "Sa.", "So."]
    private static let inset = 6.0

    init(report: CycleReport, selected: Binding<DayKey>) {
        self.report = report
        _selected = selected
        _visibleMonth = State(initialValue: Self.month(of: selected.wrappedValue))
    }

    private static func month(of day: DayKey) -> DayKey { DayKey(year: day.year, month: day.month, day: 1) }

    private static func next(_ month: DayKey, by count: Int) -> DayKey {
        let index = month.year * 12 + month.month - 1 + count
        return DayKey(year: index / 12, month: index % 12 + 1, day: 1)
    }

    private var current: DayKey { Self.month(of: report.today) }

    /// Zwölf Monate zurück, mit älteren Einträgen bis 24, nach vorn bis zum Ende der Spanne.
    private var months: [DayKey] {
        // Nie weiter zurück als geladen wird: Ältere Einträge verschwänden beim nächsten Laden.
        let loaded = Self.next(Self.month(of: report.today.adding(-CycleModel.history)), by: 1)
        var first = Self.next(current, by: -12)
        if let oldest = report.marks.keys.min(), oldest < first { first = max(Self.month(of: oldest), loaded) }
        let last = report.estimate.map { max(Self.month(of: $0.latest), current) } ?? current
        var months = [first]
        while let latest = months.last, latest < last { months.append(Self.next(latest, by: 1)) }
        return months
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            title.padding(.horizontal, Theme.Space.l)
            weekdays.padding(.top, Theme.Space.m).padding(.bottom, 6)
            line
            pager.padding(.vertical, 6)
            line
            legend.padding(.horizontal, Theme.Space.l).padding(.vertical, Theme.Space.m)
        }
        // Reicht weit nach oben, damit die Fläche auch hinter den Leisten und beim Ziehen geschlossen bleibt.
        .background { Theme.raised.padding(.top, -1200) }
    }

    private var line: some View { Theme.line.frame(height: 1) }

    private var title: some View {
        HStack(alignment: .top) {
            PageTitle("Zyklus", subtitle: ZyklusText.month(visibleMonth ?? current))
            if selected != report.today || (visibleMonth ?? current) != current {
                Button("Heute") {
                    selected = report.today
                    show(current)
                }
                .buttonStyle(TextButtonStyle(alignment: .trailing)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.today)
            }
            arrow("Voriger Monat", symbol: "chevron.left", by: -1)
            arrow("Nächster Monat", symbol: "chevron.right", by: 1)
        }
    }

    private func show(_ month: DayKey) { withAnimation(reduceMotion ? nil : .smooth) { visibleMonth = month } }

    private func arrow(_ label: String, symbol: String, by count: Int) -> some View {
        let target = Self.next(visibleMonth ?? current, by: count), exists = months.contains(target)
        return Button { show(target) } label: {
            Image(systemName: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(exists ? Theme.text : Theme.textFaint.opacity(0.5))
                .frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).disabled(!exists).accessibilityLabel(label)
    }

    private var weekdays: some View {
        HStack(spacing: 0) {
            ForEach(Self.weekdays, id: \.self) { name in
                Text(name).font(.footnote.weight(.medium)).foregroundStyle(Theme.textFaint).lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, Self.inset).accessibilityHidden(true)
    }

    private var pager: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 0) {
                ForEach(months, id: \.self) { month in
                    grid(month).containerRelativeFrame(.horizontal).id(month)
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $visibleMonth)
        // So hoch wie der gezeigte Monat: Eine leere sechste Zeile schöbe die Kacheln aus dem Bild.
        .frame(height: CGFloat(rows(visibleMonth ?? current)) * rowHeight)
        .clipped()
    }

    /// Leere Felder vor dem Ersten.
    private func lead(_ month: DayKey) -> Int { (Calendar.current.component(.weekday, from: month.start().addingTimeInterval(43_200)) + 5) % 7 }

    private func rows(_ month: DayKey) -> Int { (lead(month) + Self.next(month, by: 1).days(since: month) + 6) / 7 }

    /// Tage anderer Monate bleiben leer.
    private func grid(_ month: DayKey) -> some View {
        let lead = lead(month)
        let count = Self.next(month, by: 1).days(since: month)
        return VStack(spacing: 0) {
            ForEach(0..<rows(month), id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { column in
                        let index = row * 7 + column - lead
                        if index >= 0, index < count { cell(DayKey(year: month.year, month: month.month, day: index + 1)).frame(height: rowHeight) }
                        else { Color.clear.frame(maxWidth: .infinity, maxHeight: rowHeight).accessibilityHidden(true) }
                    }
                }
            }
        }
        .padding(.horizontal, Self.inset)
    }

    private func cell(_ day: DayKey) -> some View {
        let mark = report.marks[day], isPlanned = mark == nil && (report.estimate.map { day >= $0.earliest && day <= $0.latest } ?? false)
        return ZyklusTag(day: day, mark: mark, isPlanned: isPlanned, isToday: day == report.today, isFuture: day > report.today, isSelected: day == selected) {
            selected = day
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            legendRow {
                item(ZyklusKreis(mark: .light), "Leicht")
                item(ZyklusKreis(mark: .medium), "Mittel")
                item(ZyklusKreis(mark: .heavy), "Stark")
                item(ZyklusKreis(mark: .unspecified), "Stärke offen")
            }
            legendRow {
                item(ZyklusKreis(mark: .spotting), "Zwischenblutung")
                item(ZyklusKreis(mark: nil, isPlanned: true), "Geschätzter Beginn")
            }
        }
        .font(.footnote).foregroundStyle(Theme.textSoft)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func legendRow<Items: View>(@ViewBuilder _ items: () -> Items) -> some View {
        let content = items()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.l) { content }
            VStack(alignment: .leading, spacing: Theme.Space.s) { content }
        }
    }

    private func item(_ sign: ZyklusKreis, _ text: String) -> some View {
        HStack(spacing: 6) { sign.scaleEffect(0.6).frame(width: 15, height: 15); Text(text).fixedSize() }.accessibilityElement(children: .combine)
    }
}

/// Das Zeichen eines Tages: gefüllt nach Stärke, Punkt für Zwischenblutung, gestrichelt für die Spanne.
struct ZyklusKreis: View {
    let mark: CycleMark?
    var isPlanned = false, isSelected = false

    var body: some View {
        ZStack {
            switch mark {
            case .light: filled(0.4)
            case .medium: filled(0.7)
            case .heavy: filled(1)
            case .unspecified:
                Circle().fill(Theme.food)
                Image(systemName: "questionmark").font(.system(size: 15, weight: .heavy)).foregroundStyle(Theme.onAccent)
            case .spotting:
                Circle().strokeBorder(Theme.food, lineWidth: 1)
                Circle().fill(Theme.food).frame(width: 8, height: 8)
            case nil:
                if isPlanned { Circle().strokeBorder(Theme.food, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])) }
                else { Circle().strokeBorder(isSelected ? Theme.textFaint.opacity(0.6) : Theme.line, lineWidth: 1) }
            }
        }
        .frame(width: 25, height: 25)
    }

    /// Von unten gefüllt, damit die Stärke auch ohne Farbe zu sehen ist.
    private func filled(_ part: Double) -> some View {
        ZStack {
            Circle().fill(Theme.food).mask(alignment: .bottom) { Rectangle().frame(height: 25 * part) }
            Circle().strokeBorder(Theme.food, lineWidth: 1.5)
        }
    }
}

private struct ZyklusTag: View {
    let day: DayKey, mark: CycleMark?, isPlanned: Bool, isToday: Bool, isFuture: Bool, isSelected: Bool
    let select: () -> Void

    private var numberColor: Color { isToday ? Theme.today : isFuture && !isPlanned ? Theme.textFaint : Theme.text }

    var body: some View {
        Button { if !isFuture { select() } } label: {
            VStack(spacing: 6) {
                Text("\(day.day)").font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(numberColor)
                    .lineLimit(1).minimumScaleFactor(0.5)
                ZyklusKreis(mark: mark, isPlanned: isPlanned, isSelected: isSelected)
            }
            .padding(.top, 6).padding(.bottom, 7)
            .frame(width: 38)
            .background { if isSelected { Capsule().fill(Theme.cardStrong) } }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Kein `disabled`: Das System dunkelte sonst auch die geschätzten Tage ab.
        .allowsHitTesting(!isFuture)
        .accessibilityRemoveTraits(isFuture ? .isButton : [])
        .accessibilityLabel(TagebuchDatum.long(day))
        .accessibilityValue(mark.map(ZyklusText.spoken) ?? (isPlanned ? ZyklusText.planned : ZyklusText.empty))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
