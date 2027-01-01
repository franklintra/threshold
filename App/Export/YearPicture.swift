import SwiftUI
import ThresholdKit

/// A year to share: the mosaic, the countries and their days. It names no date and no town.
struct YearPicture: View {
    var report: PresenceReport
    var options: PictureOptions
    var colors: [String: Int]

    private var isStory: Bool { options.shape == .story }
    private var range: ClosedRange<Day> { .startOfYear(options.year) ... .endOfYear(options.year) }
    private var countries: [PresenceReport.Total] { report.totals.filter { $0.count.days > 0 } }
    /// The countries with a line of their own; the others share the last one.
    private var shown: [PresenceReport.Total] {
        let room = isStory ? 7 : 6
        return countries.count > room ? Array(countries.prefix(room - 1)) : countries
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: String(options.year)).font(.system(size: isStory ? 84 : 68, weight: .bold)).monospacedDigit().kerning(-2)
                .frame(height: isStory ? 76 : 60)
            Text(summary).font(.system(size: isStory ? 17 : 15, weight: .medium)).foregroundStyle(Palette.secondary).padding(.top, 6)
            Spacer(minLength: 12)
            Mosaic(ledger: report.ledger, range: range, colors: colors, columns: isStory ? 21 : 28, spacing: isStory ? 3 : 2.5)
            legend.padding(.top, isStory ? 24 : 18)
            Spacer(minLength: 12)
            HStack(alignment: .firstTextBaseline) {
                if report.toCheck > 0 { Text("Outlined: \(report.toCheck) days to check") }
                Spacer()
                Text(verbatim: "Threshold").fontWeight(.semibold)
            }
            .font(.system(size: 11)).foregroundStyle(Palette.secondary)
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 28)
        // A story has buttons of its own at the top and at the bottom.
        .padding(.top, isStory ? 68 : 26).padding(.bottom, isStory ? 60 : 20)
        .frame(width: 360, height: isStory ? 640 : 450)
        .background(Palette.ground)
        .dynamicTypeSize(.large)
    }

    private var summary: String {
        [String(localized: "\(countries.count) countries"), String(localized: "\(report.counted) days")].joined(separator: " · ")
    }

    private struct Entry { var name: String; var days: Int; var color: Color }
    private var entries: [Entry] {
        let others = countries.dropFirst(shown.count)
        // A day in two of the others counts twice here, as it does in the lines above.
        return shown.map { Entry(name: $0.country.localizedName, days: $0.count.days, color: Palette.country($0.country, in: colors)) }
            + (others.isEmpty ? [] : [Entry(name: String(localized: "\(others.count) other countries"), days: others.reduce(0) { $0 + $1.count.days }, color: Palette.secondary)])
    }

    private var legend: some View {
        let entries = entries, columns = isStory ? 1 : 2
        return VStack(spacing: isStory ? 10 : 8) {
            ForEach(Array(stride(from: 0, to: entries.count, by: columns)), id: \.self) { start in
                HStack(spacing: 28) {
                    ForEach(start..<start + columns, id: \.self) { i in
                        if i < entries.count { row(entries[i]) } else { Color.clear.frame(height: 1) }
                    }
                }
            }
        }
    }
    private func row(_ entry: Entry) -> some View {
        let side: CGFloat = isStory ? 14 : 12
        return HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: side * 0.24).fill(entry.color).frame(width: side, height: side)
            Text(entry.name).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            Text(entry.days, format: .number).fontWeight(.bold).monospacedDigit()
        }
        .font(.system(size: isStory ? 17 : 14))
        .frame(maxWidth: .infinity)
    }
}
