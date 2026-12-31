import CoreLocation
import ThresholdKit
import UIKit

/// Talks to CoreLocation. It must exist right at launch: iOS starts a closed app for a significant change or a visit, and gives the event
/// to the first manager that has a delegate.
@MainActor final class LocationService: NSObject, CLLocationManagerDelegate {
    enum Event: Sendable { case fixes([RawFix]), visit(RawVisit), permission }

    private let manager = CLLocationManager()
    private let onEvent: @MainActor (Event) -> Void
    private var waiting: [UUID: CheckedContinuation<RawFix?, Never>] = [:]

    init(onEvent: @escaping @MainActor (Event) -> Void) {
        self.onEvent = onEvent
        super.init()
        manager.delegate = self
        follow()
    }

    var permission: AppModel.Permission {
        switch manager.authorizationStatus {
        case .notDetermined: .notAsked
        case .authorizedAlways: .always
        case .authorizedWhenInUse: .whenInUse
        default: .denied
        }
    }

    /// Significant changes and visits come from the cell and Wi-Fi radios that run anyway. Only "Always" gives them in the background.
    private func follow() {
        let always = permission == .always
        manager.allowsBackgroundLocationUpdates = always
        if always {
            manager.startMonitoringSignificantLocationChanges()
            manager.startMonitoringVisits()
        } else {
            manager.stopMonitoringSignificantLocationChanges()
            manager.stopMonitoringVisits()
        }
    }

    // MARK: Permission

    /// Asks for "While using", then for "Always". Returns when the user has answered.
    func ask() async {
        if permission == .notAsked {
            await answer { manager.requestWhenInUseAuthorization() }
        }
        guard permission == .whenInUse else { return }
        // Let the first dialog go away, or it would be taken for the second one.
        for _ in 0..<20 where UIApplication.shared.applicationState != .active { try? await Task.sleep(for: .milliseconds(100)) }
        await answer { manager.requestAlwaysAuthorization() }
    }

    /// iOS does not say when a dialog closes without a change, nor that it shows none (after "Allow once", or when it has asked before).
    /// But the app is not active behind a dialog, so its state tells.
    private func answer(to request: () -> Void) async {
        let before = manager.authorizationStatus
        var sawDialog = false, quiet = 0
        request()
        while manager.authorizationStatus == before {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            if UIApplication.shared.applicationState == .active { quiet += 1 } else { sawDialog = true; quiet = 0 }
            if quiet >= (sawDialog ? 5 : 20) { return }
        }
    }

    // MARK: One fix

    /// One position, or nil when none comes in time. It costs a few seconds of radio, never a continuous GPS.
    func fix(accuracy: CLLocationAccuracy, within seconds: Double) async -> RawFix? {
        guard [.always, .whenInUse].contains(permission) else { return nil }
        let id = UUID()
        return await withCheckedContinuation { continuation in
            let isFirst = waiting.isEmpty
            waiting[id] = continuation
            if isFirst {
                manager.desiredAccuracy = accuracy
                manager.requestLocation()
            }
            Task {
                try? await Task.sleep(for: .seconds(seconds))
                guard let late = waiting.removeValue(forKey: id) else { return }
                if waiting.isEmpty { manager.stopUpdatingLocation() }
                late.resume(returning: nil)
            }
        }
    }
    private func finish(_ fix: RawFix?) {
        let all = waiting.values
        waiting = [:]
        for continuation in all { continuation.resume(returning: fix) }
    }

    // MARK: CLLocationManagerDelegate. CoreLocation calls it on the thread that made the manager: the main one.

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated { follow(); onEvent(.permission) }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let fixes = locations.map { RawFix($0) }
        MainActor.assumeIsolated {
            if waiting.isEmpty { onEvent(.fixes(fixes)) } else { finish(fixes.last) }
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        let visit = RawVisit(coordinate: Coordinate(visit.coordinate), accuracy: visit.horizontalAccuracy, arrival: visit.arrivalDate, departure: visit.departureDate)
        MainActor.assumeIsolated { onEvent(.visit(visit)) }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        MainActor.assumeIsolated { finish(nil) }
    }
}

extension Coordinate {
    init(_ c: CLLocationCoordinate2D) { self.init(latitude: c.latitude, longitude: c.longitude) }
}
extension RawFix {
    init(_ l: CLLocation) {
        self.init(instant: l.timestamp, coordinate: Coordinate(l.coordinate), accuracy: l.horizontalAccuracy,
                  altitude: l.verticalAccuracy > 0 ? l.altitude : nil, speed: l.speed)
    }
}
