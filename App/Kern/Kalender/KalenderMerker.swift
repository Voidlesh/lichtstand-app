import Foundation
import LichtstandAktionen
import Security

/// Merkt sich den Kalender, den diese App angelegt hat. Die Kennung liegt im Schlüsselbund und übersteht so eine Neuinstallation, nur auf
/// diesem iPhone. Ob eingetragen wird, steht in den Einstellungen: Nach einer Neuinstallation ist das aus, sonst räumte die leere App den Kalender aus.
@MainActor
final class KalenderMerker: PlanCalendarMemory {
    struct Failure: Error { let status: OSStatus }

    static let key = "kalender.eintragen.1", waitingKey = "kalender.wartet.1"
    private static let query: [String: any Sendable] = [
        kSecClass as String: kSecClassGenericPassword as String, kSecAttrService as String: "lichtstand.kalender", kSecAttrAccount as String: "eigener",
    ]

    func load() throws -> PlanCalendarRecord? {
        var request: [String: Any] = Self.query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
        let id = (item as? Data).map { String(decoding: $0, as: UTF8.self) }
        return PlanCalendarRecord(calendar: id, isOn: UserDefaults.standard.bool(forKey: Self.key), waits: UserDefaults.standard.bool(forKey: Self.waitingKey))
    }

    /// Zuerst die Kennung: Bricht iOS die App danach ab, ist „Eintragen“ höchstens noch aus.
    func save(_ record: PlanCalendarRecord) throws {
        if !record.isOn { UserDefaults.standard.removeObject(forKey: Self.key) }
        if record.waits { UserDefaults.standard.set(true, forKey: Self.waitingKey) } else { UserDefaults.standard.removeObject(forKey: Self.waitingKey) }
        if let id = record.calendar {
            let values: [String: Any] = [kSecValueData as String: Data(id.utf8), kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
            var status = SecItemUpdate(Self.query as CFDictionary, values as CFDictionary)
            if status == errSecItemNotFound {
                let item: [String: Any] = (Self.query as [String: Any]).merging(values) { _, new in new }
                status = SecItemAdd(item as CFDictionary, nil)
            }
            guard status == errSecSuccess else { throw Failure(status: status) }
        } else {
            let status = SecItemDelete(Self.query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
        }
        if record.isOn { UserDefaults.standard.set(true, forKey: Self.key) }
    }
}
