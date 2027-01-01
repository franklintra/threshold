import CoreLocation
import Photos
import ThresholdKit

/// Reads the date and the place of the photos. It never asks PhotoKit for an image.
///
/// Who took a photo: PhotoKit does not say it. Shared albums are left out by their source type. A photo that reached the library long
/// after it was taken counts as received (`PhotoRules.sightings`), and the reducer weighs it against the phone's own evidence. What is
/// left: photos of others in an iCloud Shared Photo Library look like the user's, and a received photo stays when nothing contradicts it.
enum PhotoScanner {
    enum Reach: Sendable {
        case everything
        /// What changed since the token; when PhotoKit no longer knows it, the photos taken or changed since the date, less 30 days.
        case changes(since: PHPersistentChangeToken?, orAfter: Date)
    }
    struct Found: Sendable {
        var photos: [PhotoRules.Photo] = []
        /// Every photo looked at, with a place or not: what the archive knew of them is out of date.
        var read: Set<String> = []
        /// When the newest one was taken.
        var newest: Date?
    }
    private enum Batch: Sendable { case range(PHFetchResult<PHAsset>, Range<Int>), identifiers([String]) }

    static var permission: AppModel.Permission {
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .authorized: .granted
        case .limited: .limited
        case .notDetermined: .notAsked
        default: .denied
        }
    }
    static func ask() async { _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite) }

    /// The state of the library now. Take it before a scan, so that a photo added meanwhile is read next time.
    static func token() -> Data? { try? NSKeyedArchiver.archivedData(withRootObject: PHPhotoLibrary.shared().currentChangeToken, requiringSecureCoding: true) }
    static func token(from data: Data) -> PHPersistentChangeToken? { try? NSKeyedUnarchiver.unarchivedObject(ofClass: PHPersistentChangeToken.self, from: data) }

    @concurrent static func scan(_ reach: Reach, progress: @Sendable (_ done: Int, _ total: Int) -> Void) async throws -> Found {
        let (batches, total) = batches(for: reach)
        progress(0, total)
        var found = Found(), done = 0
        try await withThrowingTaskGroup(of: (Found, Int).self) { group in
            var rest = batches.makeIterator()
            for _ in 0..<max(2, ProcessInfo.processInfo.activeProcessorCount - 1) {
                if let batch = rest.next() { group.addTask { try read(batch) } }
            }
            while let (part, count) = try await group.next() {
                found.photos += part.photos
                found.read.formUnion(part.read)
                found.newest = [found.newest, part.newest].compactMap { $0 }.max()
                done += count
                progress(done, total)
                if let batch = rest.next() { group.addTask { try read(batch) } }
            }
        }
        return found
    }

    private static func options() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.includeAssetSourceTypes = .typeUserLibrary
        return options
    }

    private static func batches(for reach: Reach) -> ([Batch], Int) {
        let options = options()
        if case .changes(let token, let date) = reach {
            if let token, let identifiers = try? changed(since: token) {
                return (stride(from: 0, to: identifiers.count, by: 500).map { .identifiers(Array(identifiers[$0..<min($0 + 500, identifiers.count)])) }, identifiers.count)
            }
            let from = date.addingTimeInterval(-30 * 86_400) as NSDate
            options.predicate = NSPredicate(format: "creationDate > %@ OR modificationDate > %@", from, from)
        }
        let all = PHAsset.fetchAssets(with: options)
        return (stride(from: 0, to: all.count, by: 1_000).map { .range(all, $0..<min($0 + 1_000, all.count)) }, all.count)
    }

    private static func changed(since token: PHPersistentChangeToken) throws -> [String] {
        var identifiers: Set<String> = []
        for change in try PHPhotoLibrary.shared().fetchPersistentChanges(since: token) {
            let details = try change.changeDetails(for: .asset)
            identifiers.formUnion(details.insertedLocalIdentifiers)
            identifiers.formUnion(details.updatedLocalIdentifiers)
        }
        return Array(identifiers)
    }

    private static func read(_ batch: Batch) throws -> (Found, Int) {
        try Task.checkCancellation()
        return autoreleasepool {
            let now = Date()
            var found = Found()
            func add(_ asset: PHAsset) {
                found.read.insert(asset.localIdentifier)
                guard let taken = asset.creationDate else { return }
                if taken <= now { found.newest = max(found.newest ?? taken, taken) }
                guard asset.mediaType == .image || asset.mediaType == .video, asset.sourceType.contains(.typeUserLibrary),
                      asset.mediaSubtypes.isDisjoint(with: [.photoScreenshot, .videoScreenRecording]),
                      let location = asset.location, CLLocationCoordinate2DIsValid(location.coordinate) else { return }
                let place = Coordinate(location.coordinate)
                guard PhotoRules.isUsable(taken: taken, coordinate: place, speed: location.speed, altitude: location.altitude, now: now) else { return }
                let sighting = Sighting(instant: taken, coordinate: place, source: .photo,
                                        accuracy: location.horizontalAccuracy > 0 ? location.horizontalAccuracy : nil, assetID: asset.localIdentifier)
                found.photos.append(.init(sighting: sighting, arrival: PhotoRules.arrival(taken: taken.addingTimeInterval(asset.duration), added: asset.addedDate)))
            }
            switch batch {
            case .range(let all, let range):
                all.enumerateObjects(at: IndexSet(integersIn: range), options: []) { asset, _, _ in add(asset) }
                return (found, range.count)
            case .identifiers(let identifiers):
                PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: options()).enumerateObjects { asset, _, _ in add(asset) }
                return (found, identifiers.count)
            }
        }
    }
}
