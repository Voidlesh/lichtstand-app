import LichtstandKit
import LichtstandUI
import SwiftUI

/// Zeit, Tage, Weckfenster und Schlummern. Nur ein Entwurf: Gestellt wird erst mit dem Knopf.
struct WeckerStellenSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var draft: WakeAlarm?
    @State private var isBusy = false
    @State private var failure: String?
    /// Fehlt die Erlaubnis, ist der Weg in die Einstellungen der eine Hauptknopf.
    @State private var needsPermission = false

    private var alarm: WakeAlarm { draft ?? model.wecker.alarm }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    if model.wecker.display.isDemo {
                        TimelineView(.everyMinute) { time in
                            if let demo = model.wecker.display.demo(now: time.date) { WeckerText(demo.text).font(.subheadline).foregroundStyle(demo.tone.color).fixedSize(horizontal: false, vertical: true) }
                        }
                    }
                    DatePicker("Weckzeit", selection: time, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel).labelsHidden().environment(\.locale, HeuteText.locale)
                        .frame(maxWidth: .infinity).frame(height: 150).mask { wheelFade }.glassCard(padding: Theme.Space.s)
                    CardSection(title: "Tage") {
                        WeckerTage(selection: bind(\.weekdays))
                        TimelineView(.everyMinute) { time in Text.ganz(daysText(now: time.date)).font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true) }
                    }
                    if model.wecker.display.hasWatch {
                        CardSection(title: "Weckfenster") {
                            PillPicker(WakeAlarm.windows, selection: bind(\.windowMinutes), wraps: true) { "\($0) Min." }
                            WeckerText(WakeText.window(alarm)).font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Toggle(isOn: bind(\.snoozes)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Schlummern").font(.headline).foregroundStyle(Theme.text)
                            Text.ganz("9 Minuten, nur am iPhone").font(.subheadline).foregroundStyle(Theme.textSoft)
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
        // Zurück aus den iPhone-Einstellungen kann die Erlaubnis da sein.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, needsPermission, !Wecker.shared.isDenied { needsPermission = false; failure = nil }
        }
    }

    /// Oben und unten läuft das Rad weich aus, ohne Reste der nächsten Zahlen.
    private var wheelFade: some View {
        LinearGradient(stops: [.init(color: .clear, location: 0.04), .init(color: .black, location: 0.2), .init(color: .black, location: 0.8), .init(color: .clear, location: 0.96)],
                       startPoint: .top, endPoint: .bottom)
    }

    private var footer: some View {
        VStack(spacing: Theme.Space.m) {
            if let failure { WeckerFehler(text: failure).glassCard() }
            if needsPermission { saveButton.buttonStyle(.trainingNebenBreit) } else { saveButton.buttonStyle(.main) }
        }
        .padding(.horizontal, Theme.Space.l).padding(.top, Self.fade).padding(.bottom, Theme.Space.s)
        // Verdeckt, was darunter durchläuft. Kurz vor der ersten Karte ist der Streifen schon dicht, sonst stünden dort halbe Zeilen.
        .background {
            VStack(spacing: 0) {
                LinearGradient(stops: [.init(color: Theme.nightPage.opacity(0), location: 0), .init(color: Theme.nightPage, location: 0.7)], startPoint: .top, endPoint: .bottom).frame(height: Self.fade)
                Theme.nightPage
            }
            .ignoresSafeArea(edges: .bottom).allowsHitTesting(false)
        }
    }
    private static let fade = 28.0

    private var saveButton: some View {
        Button(action: save) { if isBusy { ProgressView().tint(Theme.onAccent) } else { Text.ganz("Wecker stellen") } }.disabled(isBusy)
    }

    private func daysText(now: Date) -> String {
        guard alarm.weekdays.isEmpty else { return WakeText.days(alarm.weekdays) }
        guard let next = alarm.armed(at: now).next(after: now) else { return "Einmalig" }
        return "Einmalig, \(WakeText.inline(next, now: now))"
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
        isBusy = true; failure = nil; needsPermission = false
        let wanted = alarm
        Task {
            let isDone = await model.setWakeAlarm(wanted.armed(at: Date()))
            isBusy = false
            if isDone { dismiss() } else { failure = Wecker.shared.problem; needsPermission = Wecker.shared.isDenied }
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
