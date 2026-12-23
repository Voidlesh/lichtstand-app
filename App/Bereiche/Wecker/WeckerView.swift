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

    var body: some View {
        let lage = model.wecker
        DetailPage(title: "Wecker", look: .night, about: about, showsDay: false) {
            if lage.alarm.isUntouched {
                EmptyNote(symbol: "alarm", title: "Noch kein Wecker", text: "Die Uhr weckt dich kurz vor deiner Zeit, sobald du dich bewegst. Spätestens dann klingelt das iPhone.",
                          actionTitle: "Wecker stellen") { isEditing = true }
            } else {
                timeCard(lage)
                if lage.isOn { readiness(lage) }
            }
            explanation(lage.alarm)
            notes(lage)
        }
        .sheet(isPresented: $isEditing) { WeckerStellenSheet() }
        .task { await Wecker.shared.refresh() }
        // Zurück aus den iPhone-Einstellungen kann die Erlaubnis da sein.
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await Wecker.shared.refresh() } } }
    }

    private var about: [String] {
        ["Schlafphasen zeigt Apple anderen Apps erst nach der Nacht. Lichtstand misst deshalb nur Bewegung und weiß nicht, in welcher Phase du bist.",
         "Das iPhone klingelt auch bei Stummschaltung und Fokus. Es muss eingeschaltet und geladen sein."]
    }

    // MARK: Zeit

    private func timeCard(_ lage: WeckerLage) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.m) {
                Text(WakeText.time(lage.alarm)).tracking(-1).scaledFigure(56, relativeTo: .largeTitle).foregroundStyle(lage.isOn ? Theme.text : Theme.textFaint)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                if isBusy { ProgressView().frame(width: 51, height: 44) }
                Toggle("Wecker", isOn: Binding(get: { lage.isOn }, set: { isOn in switchTo(isOn, lage.alarm) }))
                    .labelsHidden().tint(Theme.accent).disabled(isBusy).frame(width: isBusy ? 0 : nil).opacity(isBusy ? 0 : 1)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(WakeText.days(lage.alarm.weekdays)).font(.headline).foregroundStyle(lage.isOn ? Theme.text : Theme.textSoft)
                TimelineView(.everyMinute) { time in
                    Text(nextText(lage, now: time.date)).font(.subheadline).foregroundStyle(Theme.textSoft)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if let failure { WeckerFehler(text: failure) }
            Rectangle().fill(Theme.textFaint.opacity(0.25)).frame(height: 1)
            Button { failure = nil; isEditing = true } label: {
                HStack { Text("Ändern").font(.headline).foregroundStyle(Theme.text); Spacer(); ArrowBox() }.frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.card).disabled(isBusy).padding(.bottom, -Theme.Space.xs)
        }
        .glassCard(featured: true)
    }

    private func nextText(_ lage: WeckerLage, now: Date) -> String {
        guard lage.isOn, let next = lage.next else { return "Aus" }
        return "\(WakeText.moment(next, now: now)), \(WakeText.distance(to: next, now: now))"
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

    private func readiness(_ lage: WeckerLage) -> some View {
        VStack(alignment: .leading, spacing: Abstand.header) {
            SectionHeader("Heute Nacht")
            VStack(spacing: Abstand.card) {
                let phone = phoneLine(lage), watch = watchLine(lage)
                WeckerZeile(symbol: "iphone", title: "iPhone", text: phone.text, color: phone.color) {
                    switch lage.status {
                    case .denied: SettingsButton()
                    case .notArmed: Button("Noch einmal versuchen") { Task { await Wecker.shared.retry() } }.buttonStyle(.glass).controlSize(.large).padding(.top, Theme.Space.xs)
                    default: EmptyView()
                    }
                }
                WeckerZeile(symbol: "applewatch", title: "Apple Watch", text: watch.text, color: watch.color) {
                    if lage.watch != .ready, lage.watch != .noWatch, case .armed = lage.status {
                        Text("Das iPhone klingelt trotzdem.").font(.footnote).foregroundStyle(Theme.textSoft)
                    }
                }
            }
        }
    }

    private func phoneLine(_ lage: WeckerLage) -> (text: String, color: Color) {
        let time = WakeText.time(lage.alarm)
        switch lage.status {
        case .off: return ("Aus", Theme.textSoft)
        case .armed: return ("Klingelt spätestens um \(time)", Theme.good)
        case .confirmed(_, let next):
            return ("Für heute aus, du bist schon wach." + (next.map { " Nächster: \(WakeText.moment($0, now: Date()))" } ?? ""), Theme.good)
        case .denied: return ("Darf nicht klingeln. Erlaube Lichtstand Wecker in den iPhone-Einstellungen.", Theme.attention)
        case .notArmed: return ("iOS hat den Wecker nicht angenommen. Stell dir zur Sicherheit einen in der Uhr-App.", Theme.attention)
        }
    }

    private func watchLine(_ lage: WeckerLage) -> (text: String, color: Color) {
        switch lage.watch {
        case .ready: return ("Bereit. Weckt dich ab \(lage.opens), wenn du dich bewegst.", Theme.good)
        case .notOpened: return ("Noch nicht bereit. Öffne vor dem Schlafen kurz Lichtstand auf der Uhr.", Theme.load)
        case .appMissing: return ("Installiere Lichtstand in der Watch-App auf deiner Uhr.", Theme.textSoft)
        case .noWatch: return ("Ohne Apple Watch klingelt nur das iPhone zur eingestellten Zeit.", Theme.textSoft)
        case .problem(.tooFar): return ("Der Termin liegt mehr als 36 Stunden entfernt. Öffne Lichtstand auf der Uhr am Abend davor.", Theme.textSoft)
        case .problem(.backgroundOff):
            return ("Schalte in der Watch-App unter Allgemein die Hintergrundaktualisierung für Lichtstand ein und öffne es dann auf der Uhr.", Theme.attention)
        case .problem(.notApproved): return ("Die Uhr lässt Lichtstand gerade nicht wecken. Öffne Lichtstand auf der Uhr und tippe auf „Noch einmal stellen“.", Theme.attention)
        case .problem(.stuck): return ("Die Uhr hält noch am alten Wecker fest. Starte sie neu und öffne dort Lichtstand.", Theme.attention)
        case .problem(.other): return ("Die Uhr konnte sich nicht stellen. Öffne Lichtstand auf der Uhr noch einmal.", Theme.attention)
        }
    }

    // MARK: Erklärung und Hinweise

    private func explanation(_ alarm: WakeAlarm) -> some View {
        CardSection(title: "So weckt dich Lichtstand") {
            step("waveform.path", "In den letzten \(alarm.windowMinutes) Minuten achtet die Uhr auf Bewegung. Im tiefen Schlaf bewegst du dich selten, deshalb ist das meist ein guter Moment.")
            step("hand.tap.fill", "Tippe auf der Uhr auf „Ich bin wach“, dann bleibt das iPhone still. „Stopp“ hält nur die Uhr an.")
            step("applewatch", "Die Uhr stellt sich, wenn du Lichtstand dort öffnest. Nach einem Neustart der Uhr öffne es noch einmal.")
        }
    }
    private func step(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            Image(systemName: symbol).foregroundStyle(Theme.sleep).frame(width: 24).accessibilityHidden(true)
            Text(text).font(.subheadline).lineSpacing(3).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func notes(_ lage: WeckerLage) -> some View {
        if let text = lage.demoText { WeckerZeile(symbol: "theatermasks.fill", title: "Demo-Modus", text: text, color: Theme.textSoft) { EmptyView() } }
        if lage.isOn, let text = Wecker.expiryText(next: lage.next) {
            WeckerZeile(symbol: "hourglass", title: "App läuft ab", text: text, color: Theme.attention) { EmptyView() }
        }
    }
}

/// Zeile mit Ring, Titel und farbigem Satz, darunter auf Wunsch ein Knopf oder Zusatz.
private struct WeckerZeile<Extra: View>: View {
    let symbol: String, title: String, text: String, color: Color
    @ViewBuilder let extra: () -> Extra
    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            IconRing(symbol, color: color).frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 3) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).foregroundStyle(Theme.text)
                    Text(text).font(.subheadline).foregroundStyle(color)
                }
                .accessibilityElement(children: .combine)
                extra()
            }
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .glassCard(padding: Theme.Space.m, radius: Theme.Radius.row)
    }
}

private struct SettingsButton: View {
    @Environment(\.openURL) private var openURL
    var body: some View {
        Button("iPhone-Einstellungen öffnen") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
            .buttonStyle(.glass).controlSize(.large).padding(.top, Theme.Space.xs)
    }
}

/// Grund, warum nichts gestellt wurde. Fehlt die Erlaubnis, führt ein Knopf zu den Einstellungen.
struct WeckerFehler: View {
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Label(text, systemImage: "exclamationmark.triangle.fill").font(.subheadline).foregroundStyle(Theme.attention).fixedSize(horizontal: false, vertical: true)
            if Wecker.shared.isDenied { SettingsButton() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
