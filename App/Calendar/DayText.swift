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
}

extension AppModel {
    /// How a day is known, in the words of the user.
    func reason(for day: Day) -> String {
        let record = ledger[day]
        switch record.status {
        case .manual:
            return record.countries.isEmpty ? String(localized: "You said that this day counts nowhere") : String(localized: "You set this")
        case .observed:
            let sources = Set(sightings(on: day).map { $0.source == .photo })
            if sources == [true] { return String(localized: "Seen in your photos") }
            return sources.count == 2 ? String(localized: "Seen by location and in your photos") : String(localized: "Seen by location")
        case .inferred:
            var before = day, after = day
            while ledger[before].status == .inferred { before = before.advanced(by: -1) }
            while ledger[after].status == .inferred { after = after.advanced(by: 1) }
            if let country = record.countries.last, ledger[after].counts { return String(localized: "Between two days \(country.located)") }
            return String(localized: "Nothing seen since \(before.formatted()), so the country stays the same")
        case .unresolved:
            if record.candidates.isEmpty { return String(localized: "Unknown") }
            return String(localized: "Unknown: \(record.candidates.map(\.localizedName).formatted(.list(type: .or)))")
        case .empty:
            return day > today ? String(localized: "This day is still to come") : String(localized: "Before the first day Threshold knows")
        }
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
    @MainActor func restore(in model: AppModel) {
        model.clearOverrides(days)
        for o in old { model.setDays(o.day...o.day, to: o.countries, note: o.note) }
    }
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
