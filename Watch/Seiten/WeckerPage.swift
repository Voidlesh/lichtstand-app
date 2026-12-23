import LichtstandKit
import LichtstandUI
import SwiftUI
import WatchKit

/// Ob die Uhr heute Nacht weckt und was dafür noch fehlt.
struct WeckerPage: View {
    @Environment(WeckerUhr.self) private var wake
    @State private var battery: Int?
    private static let lowBattery = 30

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                WatchTitle("Wecker", detail: wake.alarm.flatMap { $0.isOn ? WakeText.days($0.weekdays) : nil })
                if let alarm = wake.alarm, alarm.next(after: wake.now) != nil || isRunning {
                    if wake.phoneIsSilent { line("exclamationmark.triangle.fill", "Das iPhone klingelt nicht. Öffne dort Lichtstand.", Theme.attention) }
                    HStack(spacing: 6) {
                        Text(WakeText.time(alarm)).font(.figure(42)).foregroundStyle(Theme.sleep).minimumScaleFactor(0.7).lineLimit(1)
                        Spacer(minLength: 0)
                        Image(systemName: "alarm.fill").font(.title2).foregroundStyle(Theme.sleep).accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .combine)
                    state(alarm)
                } else {
                    WatchNote(symbol: "alarm", title: "Kein Wecker gestellt", text: "Stell ihn auf dem iPhone unter Schlaf.", color: Theme.sleep).padding(.top, Theme.Space.m)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .pageInset()
        }
        .onAppear(perform: readBattery)
    }

    private var isRunning: Bool { if case .listening = wake.phase { true } else { false } }

    @ViewBuilder private func state(_ alarm: WakeAlarm) -> some View {
        switch wake.phase {
        case .listening, .ringing:
            line("waveform.path", "Achtet auf Bewegung", Theme.good)
            Button { wake.confirm() } label: { Text("Ich bin wach").frame(maxWidth: .infinity) }
                .mainButton().accessibilityHint("Schaltet auch den Wecker am iPhone aus.")
        case .planned(let ticket) where wake.isBooked(ticket):
            line("checkmark.circle.fill", "Bereit", Theme.good)
            text(ticket.windowMinutes == 0 ? "Weckt dich um \(Format.time(ticket.occurrence))." : "Weckt dich ab \(Format.time(ticket.opens)), wenn du dich bewegst.")
            if let battery, battery < Self.lowBattery { line("battery.25percent", "Akku \(battery) %. Lade die Uhr vorher auf.", Theme.load) }
        case .planned:
            HStack(spacing: Theme.Space.s) { ProgressView().frame(width: 20, height: 20); Text("Wird gestellt").font(.footnote).foregroundStyle(Theme.textSoft) }
        case .idle:
            if let problem = wake.problem { trouble(problem, alarm) } else { again(alarm) }
        }
    }

    @ViewBuilder private func trouble(_ problem: WatchReadiness.Problem, _ alarm: WakeAlarm) -> some View {
        if problem == .tooFar {
            Text(alarm.next(after: wake.now).map { "\(WakeText.evening(before: $0, now: wake.now)) wieder öffnen" } ?? "Später wieder öffnen")
                .font(.headline).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            text("Die Uhr stellt sich höchstens 36 Stunden vorher.")
        } else {
            line("exclamationmark.triangle.fill", reason(problem), Theme.attention)
            again(alarm)
        }
    }

    @ViewBuilder private func again(_ alarm: WakeAlarm) -> some View {
        Button { wake.activate() } label: { Text("Noch einmal stellen").frame(maxWidth: .infinity) }.softButton()
        if !wake.phoneIsSilent { text("Das iPhone klingelt um \(WakeText.time(alarm)).") }
    }

    private func reason(_ problem: WatchReadiness.Problem) -> String {
        switch problem {
        case .backgroundOff: "Schalte am iPhone in der Watch-App unter Allgemein die Hintergrundaktualisierung für Lichtstand ein."
        case .notApproved: "Die Uhr lässt Lichtstand gerade nicht wecken."
        case .stuck: "Die Uhr hält noch am alten Wecker fest. Starte sie neu und öffne Lichtstand."
        case .tooFar, .other: "Die Uhr konnte sich nicht stellen."
        }
    }

    private func line(_ symbol: String, _ words: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol).accessibilityHidden(true)
            Text(words).fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote.weight(.medium)).foregroundStyle(color)
    }
    private func text(_ words: String) -> some View {
        Text(words).font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
    }

    private func readBattery() {
        let device = WKInterfaceDevice.current()
        device.isBatteryMonitoringEnabled = true
        let isCharging = device.batteryState == .charging || device.batteryState == .full
        battery = device.batteryLevel < 0 || isCharging ? nil : Int((device.batteryLevel * 100).rounded())
    }
}
