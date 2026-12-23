import LichtstandKit
import LichtstandUI
import SwiftUI

/// Monat und wischbare Woche. Tage mit Einträgen tragen einen Punkt, die Zukunft ist gesperrt.
struct TagebuchWochenleiste: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visibleWeek: DayKey?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            header
            weeksScroller
        }
        .onAppear { visibleWeek = TagebuchDatum.weekStart(model.selectedDay) }
        .onChange(of: model.selectedDay) { _, day in
            show(TagebuchDatum.weekStart(day))
        }
    }

    private func show(_ week: DayKey) {
        withAnimation(reduceMotion ? nil : .smooth) { visibleWeek = week }
    }

    private var header: some View {
        HStack {
            Text(TagebuchDatum.month((visibleWeek ?? TagebuchDatum.weekStart(model.selectedDay)).adding(3)))
                .font(.headline)
                .foregroundStyle(Theme.textSoft)
            Spacer()
            if model.selectedDay != .today || visibleWeek != TagebuchDatum.weekStart(.today) {
                Button("Heute") {
                    model.selectedDay = .today
                    show(TagebuchDatum.weekStart(.today))
                }
                .buttonStyle(.glass)
            }
        }
        .frame(minHeight: 44)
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
        HStack(spacing: Theme.Space.xs) {
            ForEach(0..<7, id: \.self) { offset in
                let day = start.adding(offset)
                TagebuchTagKnopf(day: day, isSelected: day == model.selectedDay, hasEntries: marked.contains(day)) {
                    model.selectedDay = day
                }
            }
        }
    }
}

private struct TagebuchTagKnopf: View {
    let day: DayKey
    let isSelected: Bool
    let hasEntries: Bool
    let select: () -> Void

    private var isFuture: Bool { day > .today }

    var body: some View {
        Button(action: select) {
            VStack(spacing: Theme.Space.xs) {
                Text(TagebuchDatum.weekday(day)).font(.caption2)
                Text("\(day.day)").font(.system(.headline).monospacedDigit())
                Circle()
                    .fill(isSelected ? Theme.onAccent : Theme.sleep)
                    .frame(width: 6, height: 6)
                    .opacity(hasEntries ? 1 : 0)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(isSelected ? Theme.onAccent : (isFuture ? Theme.textFaint : Theme.text))
            .padding(.vertical, Theme.Space.s)
            .frame(maxWidth: .infinity, minHeight: 68)
            .background(isSelected ? Theme.recovery : Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay { if day == .today { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.recovery, lineWidth: 1.5) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
        .opacity(isFuture ? 0.4 : 1)
        .accessibilityLabel(TagebuchDatum.long(day))
        .accessibilityValue(hasEntries ? "mit Einträgen" : "ohne Einträge")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
