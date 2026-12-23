#if canImport(AlarmKit) && os(iOS)
import AlarmKit

/// Live-Aktivität des Weckers beim Schlummern. App und Widget-Erweiterung benutzen denselben Typ.
public struct WakeMetadata: AlarmMetadata { public init() {} }
#endif
