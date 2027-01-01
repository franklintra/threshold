import Foundation

/// Everything the app knows. It is the file on disk and the backup the user exports.
public struct Archive: Codable, Hashable, Sendable {
    /// The newest format this app can read. Raise it only when an older app would misread the file; a new optional field needs no raise.
    static let currentVersion = 1

    public var version = 1
    public var sightings: [Sighting] = []
    public var overrides: [DayOverride] = []
    public var rules: [Rule] = []
    public var settings = Settings()
    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // First, because the rest of a newer file may not decode at all.
        version = try c.decode(Int.self, forKey: .version)
        guard version <= Self.currentVersion else { throw ArchiveError.newerVersion }
        // Required: any other JSON object would pass for an empty archive, and a restore would erase everything.
        sightings = try c.decode([Sighting].self, forKey: .sightings)
        overrides = try c.value(.overrides, default: [])
        rules = try c.value(.rules, default: [])
        settings = try c.value(.settings, default: Settings())
    }

    public struct Settings: Codable, Hashable, Sendable {
        public var ledger = LedgerSettings()
        /// The colours of the most visited countries: for each, an index in the palette. See `CountryColors`.
        public var colors: [String: Int] = [:]
        /// Countries that the user says they have been to, without a date. They are on the map and count no day.
        public var visited: [CountryCode] = []
        /// Set while the app keeps a copy in iCloud. Only the device whose archive holds the same one writes it.
        public var cloudID: UUID?
        public var onboarded = false
        public var alertsEnabled = false
        /// The newest photo already read, so that a later scan is short.
        public var photosReadUntil: Date?
        public init() {}

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            ledger = try c.value(.ledger, default: LedgerSettings())
            colors = try c.value(.colors, default: [:])
            visited = try c.value(.visited, default: [])
            cloudID = try c.decodeIfPresent(UUID.self, forKey: .cloudID)
            onboarded = try c.value(.onboarded, default: false)
            alertsEnabled = try c.value(.alertsEnabled, default: false)
            photosReadUntil = try c.decodeIfPresent(Date.self, forKey: .photosReadUntil)
        }
    }
}

public enum ArchiveError: Error, Equatable, LocalizedError {
    /// A later version of the app wrote the file.
    case newerVersion
    /// The file on disk and its copy are both damaged.
    case damaged
    /// The file to restore is not a backup of this app, or it is damaged.
    case notABackup

    public var errorDescription: String? {
        switch self {
        case .newerVersion: localized("A newer version of Threshold wrote this file. Update the app to open it.")
        case .damaged: localized("Threshold cannot read its file, and the copy of it is damaged too. Restore a backup.")
        case .notABackup: localized("This file is not a Threshold backup, or it is damaged.")
        }
    }
}

/// The kit has no string catalog of its own: the one of the app holds its texts (Strings/engine.json).
func localized(_ key: String, _ arguments: CVarArg...) -> String {
    let format = Bundle.main.localizedString(forKey: key, value: nil, table: nil)
    return arguments.isEmpty ? format : String(format: format, arguments: arguments)
}

/// Keeps the archive in one file. Writes are atomic, and the last good file stays next to it.
public actor Vault {
    public let url: URL
    /// Whether the file at `url` was read or written whole. Only such a file may replace the good copy.
    private var isKnownGood = false
    private var previous: URL { url.appendingPathExtension("previous") }

    public init(url: URL) { self.url = url }

    /// The archive; an empty one on first use. When the file is damaged it falls back to the last good copy, and throws only
    /// when neither can be read, so that a damaged file is never overwritten by an empty one.
    public func load() throws -> Archive {
        if let archive = try read(url) { isKnownGood = true; return archive }
        if let archive = try read(previous) { return archive }
        guard !exists(url), !exists(previous) else { throw ArchiveError.damaged }
        return Archive()
    }

    public func save(_ archive: Archive) throws {
        var archive = archive
        archive.version = Archive.currentVersion
        let data = try JSONEncoder().encode(archive)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if exists(url) {
            // The check throws for a file of a newer version or one that iOS keeps locked: neither may be overwritten.
            if try isKnownGood || read(url) != nil {
                try write(Data(contentsOf: url), to: previous)
            } else {
                // Damaged: kept aside, so that someone may still repair it.
                try write(Data(contentsOf: url), to: url.appendingPathExtension("damaged"))
            }
        }
        try write(data, to: url)
        isKnownGood = true
    }

    private func exists(_ file: URL) -> Bool { FileManager.default.fileExists(atPath: file.path) }

    /// nil when the file is absent or damaged. It throws when the file is there but cannot be opened, because then it may be good:
    /// before the first unlock after a restart, iOS lists the file and refuses to read it.
    private func read(_ file: URL) throws -> Archive? {
        guard exists(file) else { return nil }
        let data = try Data(contentsOf: file)
        do { return try JSONDecoder().decode(Archive.self, from: data) } catch ArchiveError.newerVersion { throw ArchiveError.newerVersion } catch { return nil }
    }

    private func write(_ data: Data, to file: URL) throws {
        #if os(iOS)
        // iOS wakes the app for a location while the phone is locked.
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: file, options: .atomic)
        #endif
    }
}
