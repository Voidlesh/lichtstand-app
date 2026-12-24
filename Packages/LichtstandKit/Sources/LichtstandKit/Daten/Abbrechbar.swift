import Foundation

/// Wartet auf `work`, aber nur bis zum Abbruch. `work` läuft dann ohne Zuhörer zu Ende. So lässt sich eine Antwort anhalten,
/// die noch auf eine lange Rechnung wartet.
@MainActor
public func abandonable<Value: Sendable>(_ work: @escaping @MainActor () async -> Value) async throws -> Value {
    let result = FirstResult<Value>()
    let value = await withTaskCancellationHandler {
        await withCheckedContinuation { waiting in
            result.waiting = waiting
            if Task.isCancelled { return result.give(nil) }
            Task { result.give(await work()) }
        }
    } onCancel: {
        Task { @MainActor in result.give(nil) }
    }
    guard let value else { throw CancellationError() }
    return value
}

/// Gibt nur das erste Ergebnis weiter.
@MainActor
private final class FirstResult<Value: Sendable> {
    var waiting: CheckedContinuation<Value?, Never>?
    func give(_ value: Value?) { waiting?.resume(returning: value); waiting = nil }
}
