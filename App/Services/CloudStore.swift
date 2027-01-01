import Foundation
import ThresholdKit

/// The copy of the archive in the user's own iCloud account. It is one value of the key-value store, so there is no file and no server of ours:
/// iOS sends it when there is a network, and gives it to a new device that runs the app.
@MainActor enum CloudStore {
    /// What the app shows of the copy.
    struct Copy: Equatable {
        /// `cloudID` of the archive that wrote it.
        var owner: UUID
        var saved: Date
    }
    enum Failure: Error { case tooLarge, noCopy }

    /// Only a build signed with the iCloud entitlement has a store, and a free Apple account cannot sign one. Asking for the store without
    /// it is an error, so the one who signs says so in the Info.plist.
    static let isAvailable = Bundle.main.object(forInfoDictionaryKey: "ThresholdCloud") as? String == "YES"
    /// iCloud takes 1 MB for the whole app.
    private static let limit = 950_000
    private static let name = "archive"
    private static var store: NSUbiquitousKeyValueStore { .default }

    /// Asks iCloud for what other devices wrote. The answer comes later, and `onChange` tells.
    static func start(onChange: @escaping @MainActor @Sendable () -> Void) {
        guard isAvailable else { return }
        NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { onChange() }
        }
        store.synchronize()
    }

    /// Prints what iCloud holds when a developer starts the app from a Mac with `--cloud-report`: counts and a date, no place and no day.
    static func report(owner: UUID?) async {
        guard CommandLine.arguments.contains("--cloud-report") else { return }
        guard isAvailable else { return print("cloud: no entitlement") }
        for _ in 0..<20 where copy() == nil { store.synchronize(); try? await Task.sleep(for: .seconds(1)) }
        guard let copy = copy(), let archive = try? await archive() else { return print("cloud: no copy") }
        print("cloud: \(copy.owner == owner ? "ours" : owner == nil ? "off here" : "of another device"), saved \(copy.saved.formatted(.iso8601)), \(archive.sightings.count) proofs, \(archive.overrides.count) corrections, \(archive.settings.visited.count) visited")
    }

    static func copy() -> Copy? {
        guard isAvailable, let value = store.dictionary(forKey: name), value["archive"] is Data,
              let owner = (value["owner"] as? String).flatMap(UUID.init(uuidString:)), let saved = value["saved"] as? Date else { return nil }
        return Copy(owner: owner, saved: saved)
    }
    /// Writes the archive as the new copy; the same archive again changes nothing.
    static func save(_ archive: Archive, owner: UUID) async throws -> Copy {
        let data = try await packed(archive)
        guard data.count < limit else { throw Failure.tooLarge }
        if let old = copy(), old.owner == owner, store.dictionary(forKey: name)?["archive"] as? Data == data { return old }
        let new = Copy(owner: owner, saved: Date())
        store.set(["owner": owner.uuidString, "saved": new.saved, "archive": data] as [String: Any], forKey: name)
        store.synchronize()
        return new
    }
    static func archive() async throws -> Archive {
        guard isAvailable, let data = store.dictionary(forKey: name)?["archive"] as? Data else { throw Failure.noCopy }
        return try await unpacked(data)
    }
    static func remove() {
        guard isAvailable else { return }
        store.removeObject(forKey: name)
        store.synchronize()
    }

    @concurrent private static func packed(_ archive: Archive) async throws -> Data {
        try (Export.json(archive) as NSData).compressed(using: .lzma) as Data
    }
    @concurrent private static func unpacked(_ data: Data) async throws -> Archive {
        guard let json = try? (data as NSData).decompressed(using: .lzma) as Data else { throw ArchiveError.notABackup }
        return try Export.archive(fromJSON: json)
    }
}
