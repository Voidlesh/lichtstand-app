import LichtstandKit
import LichtstandUI
import SwiftUI

/// Zeit, Tage, Weckfenster und Schlummern. Nur ein Entwurf: Gestellt wird erst mit dem Knopf.
struct WeckerStellenSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: WakeAlarm?
    @State private var isBusy = false
    @State private var failure: String?

    private var alarm: WakeAlarm { draft ?? model.wecker.alarm }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Abstand.section) {
                    if let demo = model.wecker.display.demo(now: Date()) { WeckerText(demo.text).font(.subheadline).foregroundStyle(demo.tone.color).fixedSize(horizontal: false, vertical: true) }
                    DatePicker("Weckzeit", selection: time, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel).labelsHidden().environment(\.locale, HeuteText.locale)
                        .frame(maxWidth: .infinity).frame(height: 150).clipped().glassCard(padding: Theme.Space.s)
                    CardSection(title: "Tage") {
                        WeckerTage(selection: bind(\.weekdays))
                        Text(daysText).font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
                    }
                    if model.wecker.display.hasWatch {
                        CardSection(title: "Weckfenster") {
                            PillPicker(WakeAlarm.windows, selection: bind(\.windowMinutes), wraps: true) { "\($0) Min." }
                            Text("Die Uhr darf dich ab \(WakeText.opens(alarm)) wecken.").font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Toggle(isOn: bind(\.snoozes)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Schlummern").font(.headline).foregroundStyle(Theme.text)
                            Text("9 Minuten, nur am iPhone").font(.subheadline).foregroundStyle(Theme.textSoft)
                        }
                    }
                    .tint(Theme.accent).glassCard()
                }
                .padding(Theme.Space.l)
            }
            .safeAreaInset(edge: .bottom) { footer }
            .nightSkyBackground()
            .navigationTitle("Wecker stellen").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
        }
        .interactiveDismissDisabled(isBusy)
        .onAppear { if draft == nil { draft = model.wecker.alarm } }
    }

    private var footer: some View {
        VStack(spacing: Theme.Space.m) {
            if let failure { WeckerFehler(text: failure).glassCard() }
            Button(action: save) { if isBusy { ProgressView().tint(Theme.onAccent) } else { Text("Wecker stellen") } }
                .buttonStyle(.main).disabled(isBusy)
        }
        .padding(.horizontal, Theme.Space.l).padding(.top, Theme.Space.xl).padding(.bottom, Theme.Space.s)
        // Verdeckt, was darunter durchläuft.
        .background { LinearGradient(stops: [.init(color: Theme.nightPage.opacity(0), location: 0), .init(color: Theme.nightPage, location: 0.3)], startPoint: .top, endPoint: .bottom).ignoresSafeArea().allowsHitTesting(false) }
    }

    private var daysText: String {
        guard alarm.weekdays.isEmpty else { return WakeText.days(alarm.weekdays) }
        let now = Date()
        guard let next = alarm.armed(at: now).next(after: now) else { return "Einmalig" }
        return "Einmalig, \(DayKey(next) == .today ? "heute" : "morgen") um \(WakeText.time(alarm))"
    }

    private func bind<Value>(_ path: WritableKeyPath<WakeAlarm, Value>) -> Binding<Value> {
        Binding(get: { alarm[keyPath: path] }, set: { value in var copy = alarm; copy[keyPath: path] = value; draft = copy })
    }

    /// Ein fester Tag ohne Zeitumstellung, damit jede Uhrzeit wählbar ist.
    private var time: Binding<Date> {
        Binding(get: { Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: alarm.hour, minute: alarm.minute)) ?? Date() }, set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            var copy = alarm; copy.hour = parts.hour ?? copy.hour; copy.minute = parts.minute ?? copy.minute
            draft = copy
        })
    }

    private func save() {
        isBusy = true; failure = nil
        let wanted = alarm
        Task {
            let isDone = await model.setWakeAlarm(wanted.armed(at: Date()))
            isBusy = false
            if isDone { dismiss() } else { failure = Wecker.shared.problem }
        }
    }
}

/// Sieben runde Knöpfe. Bei großer Schrift brechen sie auf zwei Reihen um.
private struct WeckerTage: View {
    @Binding var selection: [Int]
    @ScaledMetric(relativeTo: .subheadline) private var size = 44.0

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) { ForEach(1...7, id: \.self) { day in button(day); if day < 7 { Spacer(minLength: 0) } } }
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                HStack(spacing: Theme.Space.s) { ForEach(1...4, id: \.self, content: button) }
                HStack(spacing: Theme.Space.s) { ForEach(5...7, id: \.self, content: button) }
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func button(_ day: Int) -> some View {
        let isOn = selection.contains(day), width = min(max(size, 44), 68)
        return Button { selection = (isOn ? selection.filter { $0 != day } : selection + [day]).sorted() } label: {
            Text(WakeText.shortDay(day)).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(isOn ? Theme.onAccent : Theme.textSoft).frame(width: width, height: width)
                .background(isOn ? Theme.accent : Theme.cardStrong, in: .circle).contentShape(.circle)
        }
        .buttonStyle(.plain).accessibilityLabel(WakeText.dayNames[day - 1]).accessibilityAddTraits(isOn ? [.isSelected] : [])
    }
}
