import Foundation
import LichtstandKit
import Observation
import OSLog
import UIKit
import UserNotifications

/// Der echte Wecker am iPhone, auch im Demo-Modus. Verbindet den Ablauf im Rechenkern (`PhoneWaker`) mit AlarmKit, Datei, Uhr und Mitteilungen.
@MainActor @Observable
final class Wecker {
    static let shared = Wecker()

    private(set) var alarm = WakeAlarm()
    private(set) var status = WakeStatus.off
    private(set) var watch = WatchStatus.noWatch
    /// Warum das letzte Stellen nicht ging, in Nutzersprache.
    private(set) var problem: String?
    var isDenied: Bool { service.permission == .denied }

    @ObservationIgnored private let service: any AlarmService
    @ObservationIgnored private let waker: PhoneWaker
    @ObservationIgnored private let log = Logger(subsystem: "Lichtstand", category: "Wecker")

    private init() {
        #if DEBUG
        let service: any AlarmService = WeckerProbe.current ?? AlarmKitDienst()
        #else
        let service: any AlarmService = AlarmKitDienst()
        #endif
        self.service = service
        waker = PhoneWaker(service: service, store: WeckerDatei())
        waker.onError = { [log] text in log.error("\(text, privacy: .public)") }
        waker.onChange = { [weak self] in self?.publish() }
        (service as? AlarmKitDienst)?.observe { [weak self] in await self?.refresh() }
        publish()
    }

    // MARK: Aufträge

    /// Beim Start: der neuere der beiden Stände. `own` ist `nil`, wenn die Sammlung nicht lesbar war. Der Abgleich mit iOS läuft danach für sich.
    func follow(_ own: WakeAlarm?) -> WakeAlarm? {
        let newer = waker.follow(own)
        refreshSoon()
        return newer
    }

    /// Stellt den Wecker oder schaltet ihn aus. `false`: `problem` sagt, was jetzt gilt.
    func set(_ alarm: WakeAlarm) async -> Bool {
        let isDone = await waker.set(alarm)
        await planExpiryNotice()
        return isDone
    }

    func refresh() async { await waker.refresh(); await planExpiryNotice() }
    /// Fragt vorher nach der Erlaubnis, falls iOS das noch nie getan hat.
    func retry() async { await waker.retry(); await planExpiryNotice() }
    func report(_ readiness: WatchReadiness) async { await inBackground("Meldung der Uhr") { await waker.report(readiness) } }
    /// Löscht erst `others`, dann den Wecker. Kehrt sofort zurück, auch wenn iOS nicht antwortet.
    func eraseAll(after others: @MainActor () -> Void) {
        let cleanup = waker.eraseAll(after: others)
        Task { await inBackground("Wecker löschen") { await cleanup.value; await planExpiryNotice() } }
    }

    /// „Ich bin wach“ von der Uhr. iOS weckt die App dafür auch im Hintergrund.
    func confirm(_ confirmation: WakeConfirmation) async -> WakeReply {
        let reply = await inBackground("Wecker absagen") { await waker.confirm(confirmation) }
        log.info("Bestätigung der Uhr: \(reply.isOff ? "Termin ist aus" : "Termin bleibt", privacy: .public)")
        return reply
    }

    /// Kopplung oder Installation auf der Uhr hat sich geändert.
    func watchChanged() {
        waker.evaluate()
        refreshSoon()
    }
    private func refreshSoon() { Task { await inBackground("Wecker abgleichen") { await self.refresh() } } }

    /// Hält die App wach, bis die Arbeit fertig ist, wenn iOS sie nur kurz geweckt hat.
    private func inBackground<Value>(_ name: String, _ work: @MainActor () async -> Value) async -> Value {
        let time = BackgroundTime(name)
        defer { time.end() }
        return await work()
    }

    // MARK: Anzeige

    /// Der echte Wecker für alle Stellen der App.
    var display: WakeDisplay { WakeDisplay(alarm: alarm, status: status, watch: watch, expiry: Self.expiry) }

    private func publish() {
        let record = waker.record, now = Date()
        alarm = record.alarm; status = waker.status; problem = waker.problem
        watch = watchStatus(record, now: now)
        if let wake = WakeReport.watch(display, isChecked: waker.isChecked, now: now) { PhoneLink.shared.setWake(wake) }
        notify(now: now)
    }

    private func watchStatus(_ record: WakeRecord, now: Date) -> WatchStatus {
        #if DEBUG
        if let probe = WeckerProbe.current { return probe.watch }
        #endif
        switch PhoneLink.shared.watch {
        case .none: return .noWatch
        case .appMissing: return .appMissing
        case .ok:
            let next: Date? = if case .confirmed(_, let next) = status { next } else { alarm.next(after: now) }
            return WakeRules.watchStatus(readiness: record.readiness, alarm: alarm, next: next)
        }
    }

    // MARK: Mitteilungen

    private static let alertID = "wecker-ausfall", alertKey = "wecker.gemeldet"
    /// Titel des Ausfalls, dessen Mitteilung gerade übergeben wird.
    @ObservationIgnored private var reporting: String?

    /// Fällt der Wecker aus, ohne dass jemand die App öffnet, sagt es eine Mitteilung. Wann, entscheidet `WakeReport`.
    private func notify(now: Date) {
        let center = UNUserNotificationCenter.current(), defaults = UserDefaults.standard
        switch WakeReport.notice(display, isChecked: waker.isChecked, isBackground: UIApplication.shared.applicationState == .background, told: reporting ?? defaults.string(forKey: Self.alertKey), now: now) {
        case .none: break
        case .withdraw:
            reporting = nil
            defaults.removeObject(forKey: Self.alertKey)
            center.removeDeliveredNotifications(withIdentifiers: [Self.alertID])
        case .send(let alert):
            let content = UNMutableNotificationContent()
            content.title = alert.title; content.body = alert.text; content.sound = .default
            reporting = alert.title
            Task {
                do {
                    try await center.add(UNNotificationRequest(identifier: Self.alertID, content: content, trigger: nil))
                    // Dauerhaft gemerkt erst jetzt: Endet die App vorher, meldet es der nächste Start. Lieber einmal zu viel.
                    if reporting == alert.title { defaults.set(alert.title, forKey: Self.alertKey); reporting = nil }
                    // Hat sich der Ausfall inzwischen erledigt, verschwindet sie gleich wieder. Steht der Merker, ist er neu gemeldet.
                    else if reporting == nil, defaults.string(forKey: Self.alertKey) == nil { center.removeDeliveredNotifications(withIdentifiers: [Self.alertID]) }
                } catch {
                    if reporting == alert.title { reporting = nil }
                    log.error("Ausfall nicht gemeldet: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    /// Ende einer selbst installierten App. Aus dem App Store geladen gibt es keins.
    static let expiry: Date? = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision").flatMap { try? Data(contentsOf: $0) }.flatMap(ProfileExpiry.date)

    /// Einen Tag vor dem Ablauf. Danach startet die App nicht mehr und kann nichts mehr sagen.
    private func planExpiryNotice() async {
        guard let expiry = Self.expiry else { return }
        let id = "wecker-ablauf", center = UNUserNotificationCenter.current(), date = expiry.addingTimeInterval(-24 * 3600)
        guard alarm.next(after: Date()) != nil, date > Date(), await center.notificationSettings().authorizationStatus == .authorized else {
            center.removePendingNotificationRequests(withIdentifiers: [id]); return
        }
        let content = UNMutableNotificationContent()
        content.title = "Dein Wecker läuft bald ab"; content.body = WakeText.expiry(expiry); content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date), repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}

/// Zusätzliche Laufzeit im Hintergrund. Geht sie zu Ende, gibt die App sie selbst zurück, sonst beendet iOS die App.
@MainActor
private final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid
    init(_ name: String) { id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in self?.end() } }
    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id); id = .invalid
    }
}

/// `wecker-stand.json` in der App Group. Vor dem ersten Entsperren nach einem Neustart ist sie gesperrt.
private struct WeckerDatei: WakeStore {
    private var url: URL { SharedContainer.directory.appendingPathComponent("wecker-stand.json") }

    func load() throws -> WakeRecord? {
        let data: Data
        do { data = try Data(contentsOf: url) } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile { return nil }
        return try JSONDecoder().decode(WakeRecord.self, from: data)
    }
    func save(_ record: WakeRecord) throws {
        try FileManager.default.createDirectory(at: SharedContainer.directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(record).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    func erase() throws { try FileManager.default.removeItem(at: url) }
}
