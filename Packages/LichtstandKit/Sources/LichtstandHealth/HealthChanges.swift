#if canImport(HealthKit)
import Foundation
import HealthKit

extension HealthGateway {
    /// Meldet neue Daten in Apple Health, gebündelt auf höchstens ein Signal je Minute. Endet der Strom, enden auch die Abfragen.
    /// Nur solange die App läuft: Zustellung im Hintergrund braucht ein bezahltes Entwicklerkonto, dafür gibt es `BackgroundRefresh`.
    public func changes(includingCycle: Bool = false) -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            guard Self.isAvailable else { continuation.finish(); return }
            let cycle: [HKSampleType] = includingCycle ? [HKCategoryType(.menstrualFlow), HKCategoryType(.intermenstrualBleeding)] : []
            let watcher = ChangeWatcher(store: store, extra: cycle) { continuation.yield() }
            continuation.onTermination = { _ in watcher.stop() }
            watcher.start()
        }
    }
}

private final class ChangeWatcher: @unchecked Sendable {
    private let store: HKHealthStore, notify: @Sendable () -> Void
    private let queue = DispatchQueue(label: "lichtstand.health.changes")
    private let types: [HKSampleType]
    // Alles Folgende nur auf `queue`.
    private var running: [HKSampleType: HKObserverQuery] = [:]
    private var stopped = false, pending = false
    private var started = Date.distantPast, last = Date.distantPast

    init(store: HKHealthStore, extra: [HKSampleType], notify: @escaping @Sendable () -> Void) {
        self.store = store; self.notify = notify
        types = [HKCategoryType(.sleepAnalysis), HKObjectType.workoutType(), HKQuantityType(.heartRateVariabilitySDNN),
                 HKQuantityType(.restingHeartRate), HKQuantityType(.stepCount)] + extra
    }

    func start() { queue.async { self.started = Date(); for type in self.types { self.observe(type) } } }

    func stop() {
        queue.async {
            self.stopped = true
            for query in self.running.values { self.store.stop(query) }
            self.running = [:]
        }
    }

    private func observe(_ type: HKSampleType) {
        guard !stopped else { return }
        let query = HKObserverQuery(sampleType: type, predicate: nil) { [weak self] _, done, error in
            let failed = error != nil
            self?.queue.async { self?.received(type, failed: failed) }
            done()
        }
        running[type] = query
        store.execute(query)
    }

    private func received(_ type: HKSampleType, failed: Bool) {
        guard !stopped else { return }
        if failed {
            // Vor der ersten Freigabe lehnt HealthKit ab und beendet die Abfrage. Das ist kein Fehler: später erneut versuchen.
            if let query = running.removeValue(forKey: type) { store.stop(query) }
            queue.asyncAfter(deadline: .now() + 60) { [weak self] in self?.observe(type) }
            return
        }
        // Jede Abfrage meldet sich beim Start einmal ohne echte Änderung.
        guard !pending, Date().timeIntervalSince(started) > 3 else { return }
        pending = true
        let wait = max(3, 60 - Date().timeIntervalSince(last))
        queue.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, !self.stopped else { return }
            self.pending = false; self.last = Date()
            self.notify()
        }
    }
}
#endif
