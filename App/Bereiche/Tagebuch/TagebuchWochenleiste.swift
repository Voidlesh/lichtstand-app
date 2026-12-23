import LichtstandKit
import LichtstandUI
import SwiftUI

/// Kopf des Journals: Titel, Monat und wischbare Woche auf abgesetzter Fläche. Tage mit Einträgen tragen einen goldenen Haken.
struct TagebuchWochenleiste: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visibleWeek: DayKey?

    private static let weekdays = ["Mo.", "Di.", "Mi.", "Do.", "Fr.", "Sa.", "So."]
    private static let inset = 6.0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            title.padding(.horizontal, Theme.Space.l)
            weekdays.padding(.top, Theme.Space.m).padding(.bottom, 6)
            line
            weeksScroller.padding(.vertical, 6)
            line
        }
        // Reicht weit nach oben, damit die Fläche auch hinter den Leisten und beim Ziehen geschlossen bleibt.
        .background { Theme.raised.padding(.top, -1200) }
        .onAppear { visibleWeek = TagebuchDatum.weekStart(model.selectedDay) }
        .onChange(of: model.selectedDay) { _, day in show(TagebuchDatum.weekStart(day)) }
    }

    private var line: some View { Theme.line.frame(height: 1) }

    private func show(_ week: DayKey) {
        withAnimation(reduceMotion ? nil : .smooth) { visibleWeek = week }
    }

    private var title: some View {
        HStack(alignment: .top) {
            PageTitle("Journal", subtitle: TagebuchDatum.month((visibleWeek ?? TagebuchDatum.weekStart(model.selectedDay)).adding(3)))
            if model.selectedDay != .today || (visibleWeek ?? TagebuchDatum.weekStart(.today)) != TagebuchDatum.weekStart(.today) {
                Button("Heute") {
                    model.selectedDay = .today
                    show(TagebuchDatum.weekStart(.today))
                }
                .buttonStyle(TextButtonStyle(alignment: .trailing)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.today)
            }
        }
    }

    /// Nur für das Auge, vorgelesen wird der Wochentag am Tag selbst.
    private var weekdays: some View {
        HStack(spacing: 0) {
            ForEach(Self.weekdays, id: \.self) { name in
                Text(name).font(.footnote.weight(.medium)).foregroundStyle(Theme.textFaint).lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, Self.inset).accessibilityHidden(true)
    }

    /// Montage aller wählbaren Wochen, mindestens zwölf, höchstens zwei Jahre.
    private var weeks: [DayKey] {
        let current = TagebuchDatum.weekStart(.today)
        var earliest = current.adding(-7 * 12)
        if let first = model.records.keys.min() { earliest = min(earliest, first) }
        if let first = model.data.journal.map(\.day).min() { earliest = min(earliest, first) }
        earliest = min(earliest, model.selectedDay)
        let count = min(current.days(since: TagebuchDatum.weekStart(earliest)) / 7, 104)
        return (0...max(count, 0)).reversed().map { current.adding(-7 * $0) }
    }

    private var daysWithEntries: Set<DayKey> {
        var days = Set(model.data.journal.map(\.day))
        for meal in model.data.meals { days.insert(DayKey(meal.date)) }
        return days
    }

    private var weeksScroller: some View {
        let marked = daysWithEntries
        return ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(weeks, id: \.self) { start in
                    week(start, marked: marked)
                        .containerRelativeFrame(.horizontal)
                        .id(start)
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $visibleWeek)
        .defaultScrollAnchor(.trailing)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func week(_ start: DayKey, marked: Set<DayKey>) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { offset in
                let day = start.adding(offset)
                TagebuchTagKnopf(day: day, isSelected: day == model.selectedDay, hasEntries: marked.contains(day)) {
                    model.selectedDay = day
                }
            }
        }
        .padding(.horizontal, Self.inset)
    }
}

private struct TagebuchTagKnopf: View {
    let day: DayKey
    let isSelected: Bool
    let hasEntries: Bool
    let select: () -> Void

    private var isFuture: Bool { day > .today }
    private var numberColor: Color { day == .today ? Theme.today : isFuture ? Theme.textFaint : Theme.text }

    var body: some View {
        Button(action: select) {
            VStack(spacing: 6) {
                Text("\(day.day)").font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(numberColor)
                    .lineLimit(1).minimumScaleFactor(0.5)
                mark
            }
            .padding(.top, 6).padding(.bottom, 7)
            .frame(width: 38)
            .background { if isSelected { Capsule().fill(Theme.cardStrong) } }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
        .accessibilityLabel(TagebuchDatum.long(day))
        .accessibilityValue(hasEntries ? "mit Einträgen" : "ohne Einträge")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var mark: some View {
        ZStack {
            if hasEntries {
                Circle().fill(Theme.gold).overlay { Circle().strokeBorder(Theme.goldEdge, lineWidth: 1) }
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.text)
            } else {
                Circle().strokeBorder(isSelected ? Theme.textFaint.opacity(0.6) : Theme.line, lineWidth: 1)
            }
        }
        .frame(width: 25, height: 25)
    }
}
