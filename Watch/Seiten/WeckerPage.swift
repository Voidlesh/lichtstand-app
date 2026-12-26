import LichtstandKit
import LichtstandUI
import SwiftUI
import WatchKit

/// Ob iPhone und Uhr heute Nacht wecken und was dafür noch fehlt. Alle Sätze kommen aus `WatchWakeDisplay`.
struct WeckerPage: View {
    @Environment(WeckerUhr.self) private var wake
    @State private var battery: Int?
    private static let lowBattery = 30

    var body: some View {
        // Der nächste Termin wechselt, während die Seite offen ist.
        TimelineView(.everyMinute) { time in page(now: wake.frozen ?? time.date) }
            .onAppear(perform: readBattery)
    }

    private func page(now: Date) -> some View {
        let display = wake.display, phone = display.phone(now: now)
        return ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                WatchTitle("Wecker", detail: display.wake.flatMap { $0.alarm.isOn ? WakeText.days($0.alarm.weekdays) : nil })
                if display.hasAlarm(now: now) {
                    // Ein Ausfall am iPhone steht vor der Uhrzeit.
                    if let phone, phone.tone == .warn { line(phone) }
                    // Auch der Akku: Unter der Uhrzeit läge er am unteren Rand.
                    if let level = lowLevel(display, now: now) { words("battery.25percent", "Akku \(level)\u{00A0}%. Lade die Uhr auf.", Theme.load).staysVisible("Akkuhinweis") }
                    if let alarm = display.wake?.alarm {
                        HStack(spacing: 6) {
                            Text(WakeText.bareTime(alarm)).font(.figure(42)).minimumScaleFactor(0.7).lineLimit(1)
                            Spacer(minLength: 0)
                            Image(systemName: "alarm.fill").font(.title2).accessibilityHidden(true)
                        }
                        .foregroundStyle(display.isExpected(now: now) ? Theme.sleep : Theme.textFaint).accessibilityElement(children: .combine)
                    }
                    // Das Beruhigende zuerst, dann die Uhr.
                    if let phone, phone.tone != .warn { line(phone) }
                    state(display, now: now)
                } else {
                    WatchNote(symbol: "alarm", title: "Kein Wecker gestellt", text: "Stell ihn auf dem iPhone unter Schlaf.", color: Theme.sleep).padding(.top, Theme.Space.m)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .pageInset()
        }
        #if DEBUG
        .defaultScrollAnchor(Pruefansicht.startsAtBottom ? .bottom : nil)
        #endif
    }

    private func lowLevel(_ display: WatchWakeDisplay, now: Date) -> Int? {
        guard let level = wake.frozenBattery ?? battery, level < Self.lowBattery, display.machine.isReady, display.action(now: now) == .none else { return nil }
        return level
    }

    @ViewBuilder private func state(_ display: WatchWakeDisplay, now: Date) -> some View {
        if let watch = display.watch(now: now) { line(watch) } else {
            HStack(spacing: Theme.Space.s) { ProgressView().frame(width: 20, height: 20); Text.ganz("Wird gestellt").font(.footnote).foregroundStyle(Theme.textSoft) }
        }
        switch display.action(now: now) {
        case .confirm:
            Button { wake.confirm() } label: { Text.ganz("Ich bin wach").frame(maxWidth: .infinity) }
                .mainButton().padding(.top, 4).accessibilityHint("Schaltet auch den Wecker am iPhone für heute aus.")
        case .retry: Button { wake.activate() } label: { Text.ganz("Noch einmal stellen").frame(maxWidth: .infinity) }.softButton().padding(.top, 4)
        case .none: EmptyView()
        }
    }

    private func line(_ line: WakeLine) -> some View {
        words(line.tone == .warn ? "exclamationmark.triangle.fill" : line.tone == .good ? "checkmark.circle.fill" : nil, line.text, line.tone.color)
    }
    private func words(_ symbol: String?, _ text: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
            WeckerText(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote.weight(.medium)).foregroundStyle(color)
    }

    private func readBattery() {
        let device = WKInterfaceDevice.current()
        device.isBatteryMonitoringEnabled = true
        let isCharging = device.batteryState == .charging || device.batteryState == .full
        battery = device.batteryLevel < 0 || isCharging ? nil : Int((device.batteryLevel * 100).rounded())
    }
}
