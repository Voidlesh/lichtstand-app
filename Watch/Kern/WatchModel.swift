import Foundation
import LichtstandHealth
import LichtstandKit
import Observation
import WidgetKit

/// Zustand der Uhr: letzter Stand vom iPhone, Ausgang zum iPhone, Wasser.
@MainActor @Observable
final class WatchModel {
    enum Page: String, Hashable { case stand, energie, stress, nacht, wecker, training, wasser }

    private(set) var state: PhoneState?
    /// Wird beim Öffnen und beim Tageswechsel erneuert, damit veraltete Stände auffallen.
    private(set) var today = DayKey.today
    private(set) var isSavingWater = false
    private var waterMemo: WaterMemo?
    var page: Page = .stand
    var notice: String?
    /// Der Wecker des iPhones, auch im Demo-Modus der echte.
    @ObservationIgnored var onWake: @MainActor (PhoneWake) -> Void = { _ in }

    /// Auf der Uhr eingetragenes Wasser, bis das iPhone es mitzählt.
    private struct WaterMemo: Codable { var day: DayKey, totalMl: Double, written: Date }

    @ObservationIgnored private var link: PhoneLink?
    @ObservationIgnored private var outbox: [WatchEvent] = []
    @ObservationIgnored private let stateFile = LocalFile<PhoneState>(name: "watch-stand.json")
    @ObservationIgnored private let outboxFile = LocalFile<[WatchEvent]>(name: "watch-ausgang.json")
    @ObservationIgnored private let waterFile = LocalFile<WaterMemo>(name: "watch-wasser.json")
    @ObservationIgnored private let health = HealthGateway()

    var snapshot: Snapshot? { state?.snapshot }
    /// Das iPhone zeigt Beispieldaten. Wasser zählt dann nur auf der Uhr mit, Trainings bleiben echt.
    var isDemo: Bool { snapshot?.isDemo ?? false }
    var isStale: Bool { snapshot.map { $0.day != today } ?? false }
    var waterGoalMl: Double { snapshot?.waterGoalMl ?? 2500 }
    /// Heutiges Wasser; `nil`, solange für heute nichts bekannt ist.
    var waterMl: Double? {
        let memo = waterMemo.flatMap { $0.day == today ? $0.totalMl : nil }
        let phone = snapshot.flatMap { $0.day == today ? $0.waterMl : nil }
        guard let memo else { return phone }
        return max(memo, phone ?? 0)
    }
    /// Bleibt auch kurz nach Mitternacht gültig, solange die Zeit noch bevorsteht.
    var bedtime: Date? { snapshot?.bedtime.flatMap { !isStale || $0 > Date() ? $0 : nil } }

    func start() {
        guard link == nil else { return }
        #if DEBUG
        if let page = Pruefansicht.page ?? (Pruefansicht.training != nil ? .training : Pruefansicht.wecker != nil ? .wecker : nil) { state = Pruefansicht.sampleState(); self.page = page; return }
        #endif
        state = stateFile.load(); outbox = outboxFile.load() ?? []; waterMemo = waterFile.load()
        let link = PhoneLink(onState: { [weak self] in self?.receive($0) }, onWake: { [weak self] in self?.onWake($0) }, onActive: { [weak self] in self?.flush() })
        self.link = link
        link.activate()
    }

    func refreshDay() { if today != .today { today = .today } }

    /// Gibt dem System Zeit, wartende Nachrichten zuzustellen, bevor die Uhr wieder schläft.
    func receiveInBackground() async {
        for _ in 0..<25 {
            try? await Task.sleep(for: .milliseconds(200))
            if let link, link.isActive, !link.hasContentPending { break }
        }
    }

    func open(_ url: URL) { if let target = url.host().flatMap(Page.init(rawValue:)) { page = target } }

    // MARK: Austausch

    private func receive(_ new: PhoneState) {
        if let state, state.sent > new.sent { return }
        if let wake = new.wake { onWake(wake) }
        if new.snapshot.isDemo != isDemo { waterMemo = nil }      // Beispiel und eigenes Wasser nicht mischen
        state = new
        refreshDay()
        if let memo = waterMemo, new.snapshot.day > memo.day || new.snapshot.waterMl >= memo.totalMl || new.sent > memo.written.addingTimeInterval(600) { waterMemo = nil }
        try? waterFile.save(waterMemo)
        do { try stateFile.save(new) } catch { notice = "Der Stand konnte auf der Uhr nicht gesichert werden: \(error.localizedDescription)" }
        publish()
    }

    /// Stand für die Komplikationen ablegen.
    private func publish() {
        guard var copy = snapshot else { return }
        if copy.day == today, let waterMl { copy.waterMl = waterMl }
        try? SharedContainer.saveSnapshot(copy)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func send(_ event: WatchEvent) {
        outbox.append(event)
        flush()
    }

    /// Fragt das iPhone direkt. `nil`: nicht erreicht.
    func ask(_ event: WatchEvent, reply: @escaping @MainActor (WakeReply?) -> Void) {
        if let link { link.ask(event, reply: reply) } else { reply(nil) }
    }

    private func flush() {
        if let link, link.isActive {
            outbox.removeAll { event in (try? link.transfer(event)) != nil }
        }
        do { try outboxFile.save(outbox.isEmpty ? nil : outbox) } catch { notice = "Der Eintrag wartet auf das iPhone, ließ sich aber nicht sichern: \(error.localizedDescription)" }
    }

    // MARK: Wasser

    /// Schreibt direkt nach Apple Health, im Demo-Modus nicht. `true`, wenn der Eintrag angenommen wurde.
    func addWater(_ ml: Double) async -> Bool {
        guard !isSavingWater else { return false }
        isSavingWater = true; defer { isSavingWater = false }
        let now = Date()
        if !isDemo {
            do {
                try await health.requestAuthorization()
                try await health.save(.water, ml, at: now)
            } catch {
                notice = "Das Wasser ist nicht eingetragen. \(error.localizedDescription)"
                return false
            }
        }
        refreshDay()
        waterMemo = WaterMemo(day: today, totalMl: (waterMl ?? 0) + ml, written: now)
        try? waterFile.save(waterMemo)
        publish()
        return true
    }
}
