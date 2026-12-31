import Foundation
import ThresholdKit

/// What belongs to this phone and not to the user's history, so it stays out of the archive and its backups.
@MainActor enum DeviceState {
    /// Up to where the photo library was read.
    struct PhotoMark: Codable {
        /// PhotoKit's change token, archived.
        var token: Data
        /// `photosReadUntil` when it was written. Another value means that the archive was replaced, so the token says nothing about it.
        var readUntil: Date
        var wasLimited: Bool
    }
    private static let defaults = UserDefaults.standard
    private static let keys = (mark: "photoMark", scanning: "photoScanUnfinished", plan: "alertPlan", borders: "borderAlerts")

    static var photoMark: PhotoMark? {
        get { defaults.data(forKey: keys.mark).flatMap { try? JSONDecoder().decode(PhotoMark.self, from: $0) } }
        set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: keys.mark) }
    }
    /// True from the start of a scan the user asked for to its end: iOS may stop the app in between.
    static var isScanUnfinished: Bool {
        get { defaults.bool(forKey: keys.scanning) }
        set { defaults.set(newValue, forKey: keys.scanning) }
    }
    /// The day of each alert in the last plan, by identifier.
    static var alertPlan: [String: Day] {
        get { days(keys.plan) }
        set { defaults.set(newValue.mapValues(\.description), forKey: keys.plan) }
    }
    /// The last day on which entering each country was announced.
    static var borderAlerts: [String: Day] {
        get { days(keys.borders) }
        set { defaults.set(newValue.mapValues(\.description), forKey: keys.borders) }
    }
    static func erase() { for key in [keys.mark, keys.scanning, keys.plan, keys.borders] { defaults.removeObject(forKey: key) } }

    private static func days(_ key: String) -> [String: Day] {
        (defaults.dictionary(forKey: key) as? [String: String] ?? [:]).compactMapValues { Day($0) }
    }
}
