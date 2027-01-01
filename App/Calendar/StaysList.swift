import SwiftUI
import ThresholdKit

/// Every stay, newest first, by year.
struct StaysList: View {
    var show: (Day) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var search = ""

    private var years: [(year: Int, stays: [Stay])] {
        var years: [(year: Int, stays: [Stay])] = []
        for stay in model.ledger.stays() where search.isEmpty || stay.country.localizedName.localizedStandardContains(search) {
            if years.last?.year == stay.first.year { years[years.count - 1].stays.append(stay) } else { years.append((stay.first.year, [stay])) }
        }
        return years
    }

    var body: some View {
        let years = years
        List {
            ForEach(years, id: \.stays.first?.id) { year, stays in
                Section {
                    ForEach(stays) { stay in Button { show(stay.first) } label: { row(stay) } }
                } header: {
                    Text(verbatim: String(year)).monospacedDigit().foregroundStyle(Palette.secondary)
                }
                .listRowBackground(Palette.surface)
            }
        }
        .scrollContentBackground(.hidden)
        .overlay {
            if years.isEmpty {
                if search.isEmpty {
                    ContentUnavailableView("No stays yet", systemImage: "suitcase", description: Text("They appear here as soon as Threshold knows where you were."))
                } else {
                    ContentUnavailableView.search(text: search)
                }
            }
        }
        .searchable(text: $search, prompt: Text("Search for a country"))
    }

    private func details(_ stay: Stay) -> String {
        let dates = (stay.first...stay.last).formatted(year: false), open = model.ledger.tallies(in: stay.first...stay.last)[stay.country]?.unchecked ?? 0
        return open > 0 ? String(localized: "\(dates), \(open) to check") : dates
    }
    private func row(_ stay: Stay) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 2).fill(model.color(stay.country)).frame(width: 4).padding(.vertical, 2)
                Text(stay.country.flag).font(.title2).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(stay.country.localizedName).font(.body.weight(.semibold)).foregroundStyle(Palette.ink)
                    Text(details(stay)).font(.subheadline).monospacedDigit().foregroundStyle(Palette.secondary)
                }
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Text("\(stay.length) days").font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(Palette.ink)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Shows it in the calendar"))
    }
}
