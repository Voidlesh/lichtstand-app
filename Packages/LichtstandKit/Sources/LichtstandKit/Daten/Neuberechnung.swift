import Foundation

/// Beleg, dass alles Eingetragene eingerechnet ist. Nur `Recalculation` stellt ihn aus. Wer für den Assistenten oder eine eigene KI
/// liest, braucht ihn, sonst bekäme sie Werte von vor dem Eintrag. Jedes Mal neu holen, nicht aufheben.
public struct Settled: Sendable { init() {} }

/// Rechnet nach Änderungen neu. Wer ändert, meldet das nur (`request`) und wartet nie. Wer frische Werte braucht, wartet (`settled`).
/// Es läuft immer höchstens eine Rechnung, deshalb kann keine ältere eine neuere überschreiben. Was währenddessen dazukommt,
/// rechnet der nächste Durchgang gesammelt mit.
@MainActor
public final class Recalculation<Input: Sendable, Output: Sendable> {
    private let read: @MainActor () -> Input?
    private let calculate: @Sendable (Input) async -> Output
    private let take: @MainActor (Output) -> Void
    /// Nummern der Änderungen: gemeldet, zum Rechnen fällig (nach der Pause) und eingerechnet.
    private var requested = 0, due = 0, finished = 0
    /// Zählt andere Herkünfte der Daten. Eine Rechnung von davor gilt nicht mehr.
    private var source = 0
    private var running: Task<Void, Never>?, pause: Task<Void, Never>?

    /// `read` holt den Stand (`nil`: Den Besitzer gibt es nicht mehr, dann ist Schluss), `calculate` rechnet abseits der Oberfläche, `take` übernimmt das Ergebnis.
    public init(read: @escaping @MainActor () -> Input?, calculate: @escaping @Sendable (Input) async -> Output, take: @escaping @MainActor (Output) -> Void) {
        self.read = read; self.calculate = calculate; self.take = take
    }

    /// Es hat sich etwas geändert. Kehrt sofort zurück. Mit `delay` werden schnelle Änderungen hintereinander zusammengefasst.
    public func request(after delay: Duration? = nil) {
        requested += 1
        pause?.cancel(); pause = nil
        guard let delay else { return start() }
        pause = Task { [weak self] in
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { self?.start() }
        }
    }

    /// Beleg ohne zu warten, `nil`, solange noch etwas einzurechnen ist.
    public var settledNow: Settled? { finished == requested ? Settled() : nil }

    /// Wartet, bis alles eingerechnet ist, was bis zu diesem Aufruf gemeldet wurde.
    public func settled() async -> Settled {
        let goal = requested
        while finished < goal { start(); await running?.value }
        return Settled()
    }

    /// Andere Herkunft der Daten: Alles Gemeldete und die laufende Rechnung gelten nicht mehr.
    public func discard() {
        source += 1; finished = requested; due = requested
        pause?.cancel(); pause = nil; running = nil
    }

    private func start() {
        pause?.cancel(); pause = nil
        due = requested
        guard running == nil, finished < due else { return }
        let source = source
        running = Task {
            while source == self.source, finished < due {
                let number = requested
                guard let input = read() else { return discard() }
                let output = await calculate(input)
                guard source == self.source else { return }
                finished = number
                take(output)
            }
            if source == self.source { running = nil }
        }
    }
}
