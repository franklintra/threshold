import Foundation
import Security
import ThresholdKit

/// Hands the snapshot from the app to the widgets through a shared keychain group. An App Group would do the same, but it has to be
/// registered on Apple's site; the keychain group works with any team, a free one included.
enum SnapshotStore {
    private static var query: [CFString: Any] {
        var q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "snapshot", kSecAttrAccount: "current", kSecUseDataProtectionKeychain: true]
        if let group = Bundle.main.object(forInfoDictionaryKey: "SharedKeychainGroup") as? String { q[kSecAttrAccessGroup] = group }
        return q
    }
    @discardableResult static func write(_ snapshot: Snapshot) -> Bool {
        guard let data = try? JSONEncoder().encode(snapshot) else { return false }
        let value: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound { return SecItemAdd(query.merging(value) { $1 } as CFDictionary, nil) == errSecSuccess }
        return status == errSecSuccess
    }
    static func read() -> Snapshot? {
        var out: CFTypeRef?
        guard SecItemCopyMatching(query.merging([kSecReturnData: true]) { $1 } as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }
}
