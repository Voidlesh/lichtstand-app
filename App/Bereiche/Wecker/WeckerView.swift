import LichtstandKit
import LichtstandUI
import SwiftUI
import UIKit

/// Der eine Wecker: Zeit, Bereitschaft von iPhone und Uhr und wie er weckt.
struct WeckerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var isEditing = false
    @State private var isBusy = false
    /// Warum der Schalter nicht umging.
    @State private var failure: String?
    @ScaledMetric(relativeTo: .subheadline) private var symbolWidth = 24.0

    var body: some View {
        let lage = model.wecker
        DetailPage(title: "Wecker", look: .night, about: about, showsDay: false) {
            // Restzeit, Tag und Ablauf ändern sich, während die Seite offen ist.
            TimelineView(.everyMinute) { time in content(lage, date: time.date) }
        }
        .sheet(isPresented: $isEditing) { WeckerStellenSheet() }
        .task { await Wecker.shared.refresh() }
        // Zurück aus den iPhone-Einstellungen kann die Erlaubnis da sein.
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await Wecker.shared.refresh() } } }
    }

    private var about: [String] {
        ["Schlafphasen zeigt Apple anderen Apps erst nach der Nacht. Lichtstand misst deshalb nur Bewegung und weiß nicht, in welcher Phase du bist.",
         "Der Wecker ist auch bei Stummschaltung und Fokus zu hören. Das iPhone muss dafür eingeschaltet und geladen sein."]
    }

    private func content(_ lage: WeckerLage, date: Date) -> some View {
        let display = lage.display, now = lage.now(date)
        return VStack(alignment: .leading, spacing: Abstand.section) {
            if let demo = display.demo(now: now) { WeckerZeile(symbol: "theatermasks.fill", title: "Demo-Modus", line: demo) }
            if display.alarm.isUntouched {
                VStack(spacing: Theme.Space.m) {
                    EmptyNote(symbol: "alarm", title: "Noch kein Wecker",
                              text: display.hasWatch ? "Die Uhr weckt dich kurz vor deiner Zeit, sobald du dich bewegst. Das iPhone ist zur eingestellten Zeit die Absicherung."
                                                     : "Stell deine Zeit. Der Wecker klingelt auch, wenn das iPhone stumm ist oder ein Fokus läuft.")
                    Button("Wecker stellen") { isEditing = true }.buttonStyle(.main)
                }
            } else {
                timeCard(display, now: now)
                readiness(display, now: now)
            }
            explanation(display, now: now)
        }
    }

    // MARK: Zeit

    private func timeCard(_ display: WakeDisplay, now: Date) -> some View {
        let line = display.card(now: now), isSafe = display.rings(now: now) != nil
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.m) {
                Text(WakeText.digits(display.alarm)).tracking(-1).scaledFigure(56, relativeTo: .largeTitle).foregroundStyle(isSafe ? Theme.text : Theme.textFaint)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                if isBusy { ProgressView().frame(width: 51, height: 44) }
                Toggle("Wecker", isOn: Binding(get: { display.isOn }, set: { isOn in switchTo(isOn, display.alarm) }))
                    .labelsHidden().tint(line.tone == .warn ? Theme.attention : Theme.accent).disabled(isBusy).frame(width: isBusy ? 0 : nil).opacity(isBusy ? 0 : 1)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(WakeText.days(display.alarm.weekdays)).font(.headline).foregroundStyle(isSafe ? Theme.text : Theme.textSoft)
                if line.tone == .warn {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true)
                        WeckerText(line.text)
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(line.tone.color)
                } else { WeckerText(line.text).font(.subheadline).foregroundStyle(line.tone.color) }
            }
            .fixedSize(horizontal: false, vertical: true)
            if let failure { WeckerFehler(text: failure, showsButton: display.fix(now: now) == nil) }
            if let fix = display.fix(now: now) { WeckerLoesung(fix: fix) }
            Rectangle().fill(Theme.textFaint.opacity(0.25)).frame(height: 1)
            Button { failure = nil; isEditing = true } label: {
                HStack { Text("Ändern").font(.headline).foregroundStyle(Theme.text); Spacer(); ArrowBox() }.frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.card).disabled(isBusy).padding(.bottom, -Theme.Space.xs)
        }
        .glassCard(featured: true)
    }

    private func switchTo(_ isOn: Bool, _ alarm: WakeAlarm) {
        isBusy = true; failure = nil
        Task {
            let isDone = await model.setWakeAlarm(isOn ? alarm.armed(at: Date()) : alarm.turnedOff(at: Date()))
            failure = isDone ? nil : Wecker.shared.problem
            isBusy = false
        }
    }

    // MARK: Bereitschaft

    @ViewBuilder private func readiness(_ display: WakeDisplay, now: Date) -> some View {
        if let phone = display.phone(now: now) {
            VStack(alignment: .leading, spacing: Abstand.header) {
                SectionHeader("Bereitschaft")
                VStack(spacing: Abstand.card) {
                    WeckerZeile(symbol: "iphone", title: "iPhone", line: phone)
                    if let watch = display.watchLine(now: now) { WeckerZeile(symbol: "applewatch", title: "Apple Watch", line: watch, extra: display.reassurance(now: now)) }
                    if let note = display.expiryNote(now: now) { WeckerZeile(symbol: "hourglass", title: "App läuft ab", line: WakeLine(note, .warn)) }
                }
            }
        }
    }

    // MARK: Erklärung

    private func explanation(_ display: WakeDisplay, now: Date) -> some View {
        let alarm = display.alarm
        return CardSection(title: display.hasWatch ? "So wirst du geweckt" : "Vor der ersten Nacht") {
            if display.hasWatch {
                step("waveform.path", "In den letzten \(alarm.windowMinutes) Minuten achtet die Uhr auf Bewegung. Im tiefen Schlaf bewegst du dich selten, deshalb ist das meist ein guter Moment.")
                step("hand.tap.fill", "Vibriert die Uhr, tippe auf „Öffnen“ und dann auf „Ich bin wach“. Nur das schaltet das iPhone für heute aus.")
                step("moon.zzz.fill", "„Stopp“ und „Weiterschlafen“ halten vor \(WakeText.digits(alarm)) nur die Uhr an.")
                step("applewatch", "Die Uhr stellt sich, wenn du Lichtstand dort öffnest. Nach einem Neustart der Uhr öffne es noch einmal.")
                if let text = display.emptyWatch(now: now) { step("battery.0percent", text) }
            }
            step("checkmark.shield.fill", "Mach einen Probelauf, bevor du dich zum ersten Mal auf den Wecker verlässt. Stell in den ersten Nächten einen zweiten Wecker in der iPhone-App „Uhr“.")
        }
    }
    private func step(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            Image(systemName: symbol).foregroundStyle(Theme.sleep).frame(width: symbolWidth).accessibilityHidden(true)
            WeckerText(text).font(.subheadline).lineSpacing(3).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Zeile mit Ring, Titel und farbigem Satz, darunter auf Wunsch ein Zusatz.
private struct WeckerZeile: View {
    let symbol: String, title: String, line: WakeLine
    var extra: String?
    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            IconRing(symbol, color: line.tone.color).frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).foregroundStyle(Theme.text)
                WeckerText(line.text).font(.subheadline).foregroundStyle(line.tone.color)
                if let extra { WeckerText(extra).font(.footnote).foregroundStyle(Theme.textSoft) }
            }
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .glassCard(padding: Theme.Space.m, radius: Theme.Radius.row)
    }
}

/// Grund, warum nichts gestellt wurde. Fehlt die Erlaubnis, führt ein Knopf zu den Einstellungen.
struct WeckerFehler: View {
    let text: String
    var showsButton = true
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: 6) { Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true); WeckerText(text) }
                .font(.subheadline).foregroundStyle(Theme.attention).fixedSize(horizontal: false, vertical: true)
            if showsButton, Wecker.shared.isDenied { WeckerLoesung(fix: .settings) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
