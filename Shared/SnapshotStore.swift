import Foundation
import Security
import ThresholdKit

/// Hands the snapshot from the app to the widgets through a shared keychain group. An App Group would do the same, but it has to be
/// registered on Apple's site; the keychain group works with any team, a free one included.
///
/// The query names no group. The system then takes the first one of the entitlements, which is the shared one in both targets. Its full
/// name starts with the team, which a build without signing does not know: a name without it is refused, and the widgets stay empty.
enum SnapshotStore {
    private static var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "snapshot", kSecAttrAccount: "current", kSecUseDataProtectionKeychain: true]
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
