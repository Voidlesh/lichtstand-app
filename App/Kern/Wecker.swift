import Foundation
import LichtstandKit
import Observation
import OSLog
import UIKit
import UserNotifications

enum WeckerErlaubnis { case unknown, allowed, denied }

/// Zugang zu den Weckern des Systems. Führt nur aus, entschieden wird in `Wecker` und im Rechenkern.
@MainActor
protocol WeckerDienst {
    var permission: WeckerErlaubnis { get }
    func requestPermission() async throws -> WeckerErlaubnis
    func existing() throws -> [UUID: PhoneAlarm.State]
    func schedule(_ alarm: PhoneAlarm) async throws
    func cancel(_ id: UUID) throws
    func stop(_ id: UUID) throws
    /// Meldet sich, sobald sich Wecker oder Erlaubnis außerhalb der App geändert haben.
    func observe(_ onChange: @escaping @MainActor () async -> Void)
}

/// Der echte Wecker am iPhone, auch im Demo-Modus. Er fällt nie still aus: Erst wird gestellt, dann abgesagt, und abgesagt wird ein
/// einzelner Termin nur nach „Ich bin wach“ in der Uhr-App.
/// Eigener Stand neben den Sammlungen, weil iOS die App für die Uhr weckt, ohne dass `AppModel` geladen wird.
@MainActor @Observable
final class Wecker {
    static let shared = Wecker()

    private struct Stand: Codable { var alarm = WakeAlarm(), confirmed: AcceptedWake?, readiness: WatchReadiness? }
    private enum Failure: Error { case notTaken, notCancelled }

    private var stand = Stand()
    private(set) var status = WakeStatus.off
    private(set) var watch = WatchStatus.noWatch
    /// Letzter Fehler in Nutzersprache.
    private(set) var problem: String?
    var alarm: WakeAlarm { stand.alarm }
    var isDenied: Bool { service.permission == .denied }

    @ObservationIgnored private let service: any WeckerDienst
    /// Solange der Stand nicht gelesen oder neu gesetzt ist, wird nichts gestellt und nichts abgesagt.
    @ObservationIgnored private var isKnown = false
    @ObservationIgnored private var last: Task<Void, Never>?
    @ObservationIgnored private let log = Logger(subsystem: "Lichtstand", category: "Wecker")
    private static var url: URL { SharedContainer.directory.appendingPathComponent("wecker-stand.json") }

    private init() {
        #if DEBUG
        service = WeckerProbe.current ?? AlarmKitDienst()
        #else
        service = AlarmKitDienst()
        #endif
        load()
        evaluate()
        service.observe { [weak self] in await self?.refresh() }
    }

    // MARK: Aufrufe

    /// Beim Start: nimmt den neueren der beiden Stände, gleicht ab und gibt ihn zurück.
    func follow(_ own: WakeAlarm) async -> WakeAlarm {
        await queued { [self] in
            load()
            // Beide Stände leer oder unlesbar: nichts anfassen, was vielleicht noch gestellt ist.
            guard isKnown || !own.isUntouched else { evaluate(); return own }
            let newer = isKnown ? WakeAlarm.newer(stand.alarm, own) : own
            if newer != stand.alarm { stand.alarm = newer; stand.confirmed = nil }
            isKnown = true
            save()
            await reconcileQuietly()
            return stand.alarm
        }
    }

    /// Stellt den Wecker oder schaltet ihn aus. `false`: nichts geändert, der bisherige gilt weiter.
    func set(_ alarm: WakeAlarm) async -> Bool {
        problem = nil
        if alarm.isOn {
            // Außerhalb der Warteschlange: Der Dialog darf eine Bestätigung der Uhr nicht aufhalten.
            guard await askPermission() else { problem = "Der Wecker ist nicht gestellt. Lichtstand braucht deine Erlaubnis."; evaluate(); return false }
        }
        return await queued { [self] in
            load()
            let old = stand
            var new = stand; new.alarm = alarm; new.confirmed = nil
            do {
                do { try await reconcile(new, includingBusy: !alarm.isOn, now: Date()) }
                // Ohne Erlaubnis klingelt nichts. Kommt sie zurück, räumt der nächste Abgleich auf.
                catch where !alarm.isOn && service.permission == .denied {}
            } catch {
                log.error("Nicht gestellt: \(error.localizedDescription, privacy: .public)")
                // Holt fehlende alte Wecker zurück und nimmt danach die neuen wieder weg. Ohne bekannten alten Stand bleibt alles, wie es ist.
                if isKnown { try? await reconcile(old, includingBusy: false, now: Date()) }
                problem = alarm.isOn ? "iOS hat den Wecker nicht angenommen. Dein bisheriger Wecker gilt weiter." : "iOS hat den Wecker nicht ausgeschaltet. Er klingelt weiterhin."
                publish()
                return false
            }
            stand = new; isKnown = true
            save(); publish()
            return true
        }
    }

    /// Abgleich ohne Änderung.
    func refresh() async {
        await queued { [self] in
            load()
            await reconcileQuietly()
        }
    }

    /// Wie `refresh`, fragt aber vorher nach der Erlaubnis, falls iOS das noch nie getan hat.
    func retry() async {
        guard await askPermission() else { evaluate(); return }
        await refresh()
    }

    /// „Ich bin wach“ von der Uhr. `true`: Der Termin klingelt sicher nicht mehr.
    func confirm(_ c: WakeConfirmation) async -> Bool {
        let task = UIApplication.shared.beginBackgroundTask(withName: "Wecker absagen")
        defer { if task != .invalid { UIApplication.shared.endBackgroundTask(task) } }
        return await queued { [self] in
            load()
            guard isKnown else { return false }
            let isOff: Bool
            switch WakeRules.verdict(c, alarm: stand.alarm, now: Date()) {
            case .ignore: isOff = false
            case .cancelNext(let occurrence): isOff = await cancelNext(occurrence)
            case .stopRinging(let occurrence): isOff = await stopRinging(occurrence)
            }
            log.info("Bestätigung der Uhr: \(isOff ? "Termin ist aus" : "Termin bleibt", privacy: .public)")
            publish()
            return isOff
        }
    }

    func report(_ readiness: WatchReadiness) {
        load()
        stand.readiness = readiness
        if isKnown { save() }
        evaluate()
    }

    /// Kopplung oder Installation auf der Uhr hat sich geändert.
    func watchChanged() { evaluate() }

    /// Beim Löschen aller Daten: sagt alles ab, auch was gerade klingelt.
    func eraseAll() async {
        await queued { [self] in
            let ids = (try? service.existing())?.keys.map { $0 } ?? []
            for id in ids { try? service.stop(id); try? service.cancel(id) }
            stand = Stand(); problem = nil
            try? FileManager.default.removeItem(at: Self.url)
            isKnown = false
            if let left = try? service.existing(), !left.isEmpty {
                // Der nächste Abgleich versucht es noch einmal.
                stand.alarm = WakeAlarm().turnedOff(at: Date()); isKnown = true
                save()
            }
            evaluate()
            await planExpiryNotice()
        }
    }

    // MARK: Abgleich

    /// Hängt Arbeit hinten an, damit nie zwei Abgleiche gleichzeitig laufen.
    private func queued<Value: Sendable>(_ work: @escaping @MainActor () async -> Value) async -> Value {
        let before = last
        let task = Task { @MainActor in
            await before?.value
            return await work()
        }
        last = Task { _ = await task.value }
        return await task.value
    }

    private func askPermission() async -> Bool {
        switch service.permission {
        case .allowed: return true
        case .denied: return false
        case .unknown: return (try? await service.requestPermission()) == .allowed
        }
    }

    /// Bringt das System auf den gewünschten Stand: erst alles Fehlende stellen und nachsehen, dann Überzähliges absagen.
    private func reconcile(_ target: Stand, includingBusy: Bool, now: Date) async throws {
        let wanted = PhoneAlarm.wanted(target.alarm, confirmed: target.confirmed, now: now)
        let before = try service.existing()
        let changes = PhoneAlarm.changes(wanted: wanted, existing: before, includingBusy: includingBusy)
        guard !changes.add.isEmpty || !changes.remove.isEmpty else { return }
        for alarm in changes.add { try await service.schedule(alarm) }
        let taken = try service.existing()
        guard changes.add.allSatisfy({ taken[$0.id] != nil }) else { throw Failure.notTaken }

        for id in changes.remove {
            if taken[id] == .busy { try? service.stop(id) }
            try? service.cancel(id)
        }
        // Ob das Absagen geklappt hat, sagt nur das System: Ein inzwischen abgelaufener Wecker wirft auch einen Fehler.
        let after = try service.existing()
        guard changes.remove.allSatisfy({ after[$0] == nil }) else { throw Failure.notCancelled }
    }

    private func reconcileQuietly() async {
        // Ohne Erlaubnis kann nichts gestellt werden, Überzähliges bleibt dann lieber stehen.
        if isKnown, service.permission == .allowed || !stand.alarm.isOn {
            do { try await reconcile(stand, includingBusy: false, now: Date()) }
            catch { log.error("Abgleich unvollständig: \(error.localizedDescription, privacy: .public)") }
        }
        publish()
        await planExpiryNotice()
    }

    private func cancelNext(_ occurrence: Date) async -> Bool {
        let now = Date()
        var new = stand
        // Eine zweite Meldung zum selben Termin lässt den Ersatzwecker, wie er ist.
        if let old = new.confirmed, abs(old.occurrence.timeIntervalSince(occurrence)) <= 60 {} else { new.confirmed = AcceptedWake(occurrence: occurrence, accepted: now) }
        stand = new
        save()
        do { try await reconcile(new, includingBusy: false, now: now) } catch { log.error("Termin nicht abgesagt: \(error.localizedDescription, privacy: .public)") }

        let kept = Set(PhoneAlarm.wanted(new.alarm, confirmed: new.confirmed, now: now).map(\.id))
        let ringers = Set(PhoneAlarm.wanted(new.alarm, confirmed: nil, now: now).map(\.id)).subtracting(kept)
        if let existing = try? service.existing(), ringers.allSatisfy({ existing[$0] == nil }), kept.allSatisfy({ existing[$0] != nil }) { return true }

        // Nicht sicher aus: Bestätigung zurücknehmen und alles wieder stellen.
        stand.confirmed = nil
        save()
        do { try await reconcile(stand, includingBusy: false, now: now) } catch { log.error("Wecker nicht vollständig: \(error.localizedDescription, privacy: .public)") }
        return Date() >= occurrence ? await stopRinging(occurrence) : false
    }

    private func stopRinging(_ occurrence: Date) async -> Bool {
        // Genau zum Termin kann das Klingeln erst einen Moment später beginnen.
        for _ in 0..<4 {
            guard let existing = try? service.existing() else { return false }
            let ringing = existing.filter { $0.value == .busy }.map(\.key)
            if !ringing.isEmpty {
                for id in ringing { try? service.stop(id) }
                return (try? service.existing())?.values.contains(.busy) == false
            }
            guard Date().timeIntervalSince(occurrence) < 5 else { return true }
            try? await Task.sleep(for: .seconds(1.5))
        }
        return true
    }

    // MARK: Stand

    private func publish() {
        evaluate()
        guard isKnown, !stand.alarm.isUntouched else { return }
        let isArmed = switch status { case .armed, .confirmed: true; case .off, .denied, .notArmed: false }
        PhoneLink.shared.setWake(PhoneWake(alarm: stand.alarm, isArmed: isArmed))
    }

    /// „Gestellt“ steht nur da, wenn iOS es bestätigt.
    private func evaluate() {
        let now = Date(), alarm = stand.alarm
        let done = stand.confirmed.flatMap { $0.occurrence > now && alarm.day(ringingAt: $0.occurrence) != nil ? $0.occurrence : nil }
        let next = done.map { alarm.next(after: $0) } ?? alarm.next(after: now)
        setWatch(next: next)
        guard alarm.isOn, next != nil || done != nil else { status = .off; return }
        let wanted = PhoneAlarm.wanted(alarm, confirmed: stand.confirmed, now: now)
        guard service.permission != .denied else { status = .denied; return }
        guard service.permission == .allowed, let existing = try? service.existing(), wanted.allSatisfy({ existing[$0.id] != nil }) else { status = .notArmed; return }
        if let done { status = .confirmed(done, next: next) } else if let next { status = .armed(next: next) }
    }

    private func setWatch(next: Date?) {
        #if DEBUG
        if let probe = WeckerProbe.current { watch = probe.watch; return }
        #endif
        switch PhoneLink.shared.watch {
        case .none: watch = .noWatch
        case .appMissing: watch = .appMissing
        case .ok: watch = WakeRules.watchStatus(readiness: stand.readiness, next: next, windowMinutes: stand.alarm.windowMinutes)
        }
    }

    /// Liest den Stand, bis es einmal geklappt hat. Vor dem ersten Entsperren nach einem Neustart ist die Datei gesperrt.
    private func load() {
        guard !isKnown, let data = try? Data(contentsOf: Self.url) else { return }
        do { stand = try JSONDecoder().decode(Stand.self, from: data); isKnown = true }
        catch { log.error("Stand unlesbar: \(error.localizedDescription, privacy: .public)") }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: SharedContainer.directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(stand).write(to: Self.url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch { log.error("Stand nicht gesichert: \(error.localizedDescription, privacy: .public)") }
    }

    // MARK: Ablauf der App

    /// Ende einer selbst installierten App. Aus dem App Store geladen gibt es keins.
    static let expiry: Date? = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision").flatMap { try? Data(contentsOf: $0) }.flatMap(ProfileExpiry.date)

    /// Hinweis, wenn die App bald oder vor dem nächsten Termin abläuft.
    static func expiryText(next: Date?, now: Date = Date()) -> String? {
        guard let expiry, expiry < now.addingTimeInterval(48 * 3600) || next.map({ expiry < $0 }) == true else { return nil }
        return text(expiry)
    }
    private static func text(_ expiry: Date) -> String {
        let time = Calendar.current.dateComponents([.hour, .minute], from: expiry)
        return "Lichtstand läuft am \(WakeText.fullDate(DayKey(expiry))) um \(String(format: "%02d:%02d", time.hour ?? 0, time.minute ?? 0)) ab. Danach ist der Wecker nicht mehr sicher. Installiere die App vorher neu über Xcode."
    }

    private func planExpiryNotice() async {
        guard let expiry = Self.expiry else { return }
        let id = "wecker-ablauf", center = UNUserNotificationCenter.current(), date = expiry.addingTimeInterval(-24 * 3600)
        guard stand.alarm.next(after: Date()) != nil, date > Date(), await center.notificationSettings().authorizationStatus == .authorized else {
            center.removePendingNotificationRequests(withIdentifiers: [id]); return
        }
        let content = UNMutableNotificationContent()
        content.title = "Dein Wecker läuft bald ab"; content.body = Self.text(expiry); content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date), repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}
