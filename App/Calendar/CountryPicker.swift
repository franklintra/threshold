import SwiftUI
import ThresholdKit

/// A searchable list of countries, the recent ones first. Put it in a `NavigationStack` and give it a title.
/// Countries are kept in the order of the taps. With a limit of 1 a tap replaces the choice; with more, a tap over the limit replaces the last one.
struct CountryPicker: View {
    @Binding var selection: [CountryCode]
    /// The most countries to choose; nil for no limit.
    var limit: Int?

    @Environment(AppModel.self) private var model
    @State private var all: [Entry] = []
    @State private var recent: [Entry] = []
    @State private var search = ""

    init(selection: Binding<[CountryCode]>, limit: Int?) {
        _selection = selection
        self.limit = limit
    }

    private struct Entry: Identifiable, Sendable {
        var country: CountryCode
        var name: String
        var id: CountryCode { country }
    }
    private var matches: [Entry] {
        all.filter { $0.name.localizedStandardContains(search) || $0.country.rawValue.localizedCaseInsensitiveCompare(search) == .orderedSame }
    }

    var body: some View {
        List {
            Group {
                if search.isEmpty {
                    if !recent.isEmpty { Section { ForEach(recent) { row($0) } } header: { Text("Recent countries").foregroundStyle(Palette.secondary) } }
                    Section { ForEach(all) { row($0) } } header: { Text("All countries").foregroundStyle(Palette.secondary) }
                } else {
                    ForEach(matches) { row($0) }
                }
            }
            .listRowBackground(Palette.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Palette.ground)
        .overlay { if !search.isEmpty, matches.isEmpty { ContentUnavailableView.search(text: search) } }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search for a country"))
        .autocorrectionDisabled()
        .tint(Palette.ink)
        .task {
            recent = model.recentCountries(6).map { Entry(country: $0, name: $0.localizedName) }
            // The first use reads the borders from the disk.
            var codes = await Task.detached { CountryIndex.shared.countries }.value
            if codes.isEmpty { codes = Locale.Region.isoRegions.map(\.identifier).filter { $0.count == 2 && $0.allSatisfy(\.isLetter) }.map { CountryCode($0) } }
            all = Set(codes + [.internationalWaters]).map { Entry(country: $0, name: $0.localizedName) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    private func row(_ entry: Entry) -> some View {
        let chosen = selection.contains(entry.country)
        return Button { toggle(entry.country) } label: {
            HStack(spacing: 12) {
                Text(entry.country.flag).font(.title3).accessibilityHidden(true)
                Text(entry.name).foregroundStyle(Palette.ink)
                Spacer(minLength: 8)
                if chosen { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Palette.ink).accessibilityHidden(true) }
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func toggle(_ country: CountryCode) {
        if limit == 1 { selection = [country]; return }
        if let i = selection.firstIndex(of: country) { selection.remove(at: i); return }
        if let limit, selection.count >= limit { selection.removeLast() }
        selection.append(country)
    }
}

/// The picker as a sheet that closes on the first tap.
struct CountrySheet: View {
    var title: LocalizedStringKey
    var choose: (CountryCode) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            CountryPicker(selection: Binding(get: { [] }, set: { if let country = $0.last { choose(country); dismiss() } }), limit: 1)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
        }
    }
}
