import Foundation
import ThresholdKit

/// What the model works out from the ledger. Plain functions.
enum Derived {
    /// Where the user is, from the ledger of today, so that a correction by hand wins here too. A guess does not say where someone is.
    static func presence(ledger: Ledger, sightings: [Sighting], today: Day) -> AppModel.Presence? {
        guard ledger[today].status != .unresolved, let country = ledger[today].countries.last else { return nil }
        var streak = 1
        while ledger[today.advanced(by: -streak)].countries.contains(country) { streak += 1 }
        let seen = sightings.lazy.filter { $0.country == country }.map(\.instant).max() ?? min(today.noonUTC, Date())
        return AppModel.Presence(country: country, place: nil, seen: seen, streak: streak)
    }

    /// iOS allows a few dozen widget reloads a day, so only a snapshot that says something new is worth one.
    static func needsReload(old: Snapshot?, new: Snapshot) -> Bool {
        guard var old else { return true }
        old.written = new.written
        return old != new
    }

    /// Four in the morning: where the phone sleeps, and early enough to correct the alerts of 10:00.
    static func nextRefresh(after now: Date, calendar: Calendar = .current) -> Date {
        calendar.nextDate(after: now, matching: DateComponents(hour: 4, minute: 0), matchingPolicy: .nextTime) ?? now.addingTimeInterval(86_400)
    }
}
