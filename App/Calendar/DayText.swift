import SwiftUI
import ThresholdKit

extension ClosedRange<Day> {
    var length: Int { lowerBound.distance(to: upperBound) + 1 }
    /// "3 – 14 October". The year is added when it is asked for or when the two ends need it.
    func formatted(year: Bool) -> String {
        if lowerBound == upperBound { return year ? lowerBound.formatted(.init().day().month(.wide).year()) : lowerBound.formatted() }
        var calendar = Calendar.current
        calendar.timeZone = .gmt
        let style = Date.IntervalFormatStyle(calendar: calendar, timeZone: .gmt).day().month(.wide)
        let dates = lowerBound.noonUTC..<upperBound.noonUTC
        return dates.formatted(year || lowerBound.year != upperBound.year ? style.year() : style)
    }
}

extension DayRecord {
    /// Where the day was, for a label or VoiceOver.
    func whereabouts(today: Day) -> String {
        switch countries.count {
        case 0: break
        case 1: return countries[0].localizedName
        case 2: return String(localized: "\(countries[0].localizedName), then \(countries[1].localizedName)")
        default: return countries.map(\.localizedName).formatted(.list(type: .and, width: .narrow))
        }
        switch status {
        case .manual: return String(localized: "Counts nowhere")
        case .unresolved: return String(localized: "To check")
        default: return day > today ? String(localized: "Not yet") : String(localized: "Nothing known")
        }
    }
    /// The same, and whether it is still to check.
    func spoken(today: Day) -> String { isToCheck && counts ? String(localized: "\(whereabouts(today: today)), to check") : whereabouts(today: today) }
}

extension DayRecord {
    /// Seen, or set by hand: what the days around it are judged by.
    fileprivate var isKnown: Bool { status == .manual || status == .observed }
}

extension AppModel {
    /// How a day is known, in the words of the user. A second line tells what is only likely.
    func reason(for day: Day) -> String {
        let record = ledger[day]
        switch record.status {
        case .manual:
            return record.countries.isEmpty ? String(localized: "You said that this day counts nowhere") : String(localized: "You set this")
        case .observed:
            let sources = Set(sightings(on: day).filter { record.countries.contains($0.country) }.map { $0.source == .photo })
            let seen = sources == [true] ? String(localized: "Seen in your photos")
                : sources.count == 2 ? String(localized: "Seen by location and in your photos") : String(localized: "Seen by location")
            return ([seen] + journeys(on: day) + [lonePhoto(on: day)].compactMap { $0 }).joined(separator: "\n")
        case .inferred:
            var before = day, after = day
            while ledger[before].status == .inferred { before = before.advanced(by: -1) }
            while ledger[after].status == .inferred { after = after.advanced(by: 1) }
            if let country = record.countries.last, ledger[after].counts { return String(localized: "Between two days \(country.located)") }
            return String(localized: "Nothing seen since \(before.formatted()), so the country stays the same")
        case .unresolved:
            return guess(for: day)
        case .empty:
            return day > today ? String(localized: "This day is still to come") : String(localized: "Before the first day Threshold knows")
        }
    }

    /// Why a day to check counts where it does.
    private func guess(for day: Day) -> String {
        let record = ledger[day]
        guard let first = record.countries.first, let last = record.countries.last else {
            return record.candidates.isEmpty ? String(localized: "Unknown") : String(localized: "Unknown: \(record.candidates.map(\.localizedName).formatted(.list(type: .or)))")
        }
        if let photo = lonePhoto(on: day) { return String(localized: "Most likely \(last.located)") + "\n" + photo }
        if first != last { return String(localized: "Most likely the day of your journey from \(first.localizedName) to \(last.localizedName)") }
        // The last day that is known before this one, and the next one after it.
        var before = day, after = day
        while !ledger[before].isKnown, ledger[before].status != .empty { before = before.advanced(by: -1) }
        while !ledger[after].isKnown, ledger[after].status != .empty { after = after.advanced(by: 1) }
        if !ledger[after].counts { return String(localized: "Most likely \(first.located): nothing was seen since \(before.formatted())") }
        if ledger[before].countries.last == first, ledger[after].countries.contains(first) { return String(localized: "Most likely \(first.located): you were there before and after") }
        return ledger[before].countries.last == first ? String(localized: "Most likely \(first.located): you were there on \(before.formatted())")
            : String(localized: "Most likely \(first.located): you were there on \(after.formatted())")
    }

    /// The journeys that put a country without a proof on a day that was seen.
    private func journeys(on day: Day) -> [String] {
        let record = ledger[day], yesterday = ledger[day.advanced(by: -1)], tomorrow = ledger[day.advanced(by: 1)]
        func sentence(_ from: CountryCode?, _ to: CountryCode?, _ other: DayRecord, isLater: Bool) -> String? {
            guard let from, let to else { return nil }
            // What the user said of the other day leaves only this one.
            if other.status == .manual { return String(localized: "Your journey between \(from.localizedName) and \(to.localizedName) fell on this day") }
            return isLater ? String(localized: "Your journey between \(from.localizedName) and \(to.localizedName) fell on this day or the next")
                : String(localized: "Your journey between \(from.localizedName) and \(to.localizedName) fell on this day or the day before")
        }
        let seen = record.countries.filter { !record.assumed.contains($0) }
        return record.assumed.flatMap { country -> [String] in
            [country == yesterday.countries.last ? sentence(country, seen.first, yesterday, isLater: false) : nil,
             country == tomorrow.countries.first ? sentence(seen.last, country, tomorrow, isLater: true) : nil].compactMap { $0 }
        }
    }

    /// "A single photo puts you in the United States", when that is all that speaks for another country.
    func lonePhoto(on day: Day) -> String? {
        guard let country = loneCountries(on: day).first else { return nil }
        let count = sightings(on: day).count { $0.country == country }
        return count > 1 ? String(localized: "\(count) photos put you \(country.located)") : String(localized: "A single photo puts you \(country.located)")
    }
    /// The countries of a day to check that only a lone photo gives.
    func loneCountries(on day: Day) -> [CountryCode] {
        let others = ledger[day].alternatives
        return others.isEmpty ? [] : others.filter { country in archive.sightings.contains { $0.day == day && $0.country == country } }
    }
    /// The countries of a day when the photo that puts it in `country` is the user's own.
    func countries(on day: Day, trusting country: CountryCode) -> [CountryCode] {
        let record = ledger[day]
        guard record.status == .observed else { return [country] }
        let trusted = record.countries.filter { !record.assumed.contains($0) } + [country]
        return sightings(on: day).reversed().reduce(into: []) { found, sighting in
            if trusted.contains(sighting.country), !found.contains(sighting.country) { found.insert(sighting.country, at: 0) }
        }
    }

    /// Says yes to what Threshold chose for these days. Returns how to take it back; nil when none of them has a choice.
    func confirm(_ runs: [ClosedRange<Day>], label: String) -> DaysUndo? {
        guard let first = runs.map(\.lowerBound).min(), let last = runs.map(\.upperBound).max() else { return nil }
        let undo = DaysUndo(first...last, label: label, in: self)
        // All in one change: each of them counts every day again, and a guess may depend on the day before it.
        let chosen = runs.flatMap { Array(ledger.records(in: $0)) }.filter { $0.isToCheck && $0.counts }
        guard !chosen.isEmpty else { return nil }
        let days = Set(chosen.map(\.day))
        replaceOverrides(first...last, with: archive.overrides.filter { (first...last).contains($0.day) && !days.contains($0.day) }
            + chosen.map { DayOverride(day: $0.day, countries: $0.countries) })
        return undo
    }
    /// The countries of the last days, newest first.
    func recentCountries(_ count: Int) -> [CountryCode] {
        var found: [CountryCode] = []
        if let presence { found.append(presence.country) }
        for record in ledger.records.reversed() {
            for country in record.countries.reversed() where !found.contains(country) { found.append(country) }
            if found.count >= count { break }
        }
        return Array(found.prefix(count))
    }
}

/// What the user had said about some days, to give it back.
struct DaysUndo: Equatable {
    var days: ClosedRange<Day>
    /// What was done, for the label next to "Undo".
    var label: String
    private var old: [DayOverride]

    @MainActor init(_ days: ClosedRange<Day>, label: String, in model: AppModel) {
        self.days = days
        self.label = label
        old = model.archive.overrides.filter { days.contains($0.day) }
    }
    @MainActor func restore(in model: AppModel) { model.replaceOverrides(days, with: old) }
}

/// The bar at the bottom of a screen that says what was done and takes it back.
struct UndoBar: View {
    var label: String
    var undo: () -> Void
    var body: some View {
        HStack(spacing: 16) {
            Text(label).font(.subheadline).foregroundStyle(Palette.ink)
            Spacer(minLength: 0)
            Button("Undo", action: undo).font(.subheadline.weight(.semibold)).frame(minHeight: 44)
        }
        .padding(.horizontal, 20).padding(.vertical, 4)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
        .padding(.horizontal, 16).padding(.bottom, 8)
        .frame(maxWidth: 560)
    }
}
