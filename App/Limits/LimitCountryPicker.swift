import SwiftUI
import ThresholdKit

/// A searchable list of countries for a limit, the user's own first. With a limit of one, a tap replaces the choice.
struct LimitCountryPicker: View {
    @Binding var selection: [CountryCode]
    /// The most countries to choose; nil for no limit.
    var limit: Int?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var all: [Entry] = []
    @State private var search = ""

    private struct Entry: Identifiable, Sendable {
        var country: CountryCode
        var name: String
        var id: CountryCode { country }
    }

    var body: some View {
        List {
            Group {
                if search.isEmpty {
                    if limit != 1 {
                        Section { Button { selection = RuleCatalog.schengen } label: { Text("Choose the whole Schengen area").foregroundStyle(Palette.ink) } }
                    }
                    let familiar = top
                    if !familiar.isEmpty { Section { rows(familiar) } header: { Text("Your countries").foregroundStyle(Palette.secondary) } }
                    Section { rows(all) } header: { Text("All countries").foregroundStyle(Palette.secondary) }
                } else {
                    rows(all.filter { $0.name.localizedStandardContains(search) })
                }
            }
            .listRowBackground(Palette.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Palette.ground)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search for a country"))
        .navigationTitle(limit == 1 ? Text("Country") : Text("Countries"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // The first use reads the borders from the disk.
            var codes = await Task.detached { CountryIndex.shared.countries }.value
            if codes.isEmpty { codes = Locale.Region.isoRegions.map(\.identifier).filter { $0.count == 2 && $0.allSatisfy(\.isLetter) }.map { CountryCode($0) } }
            all = Set(codes).subtracting([.internationalWaters]).map { Entry(country: $0, name: $0.localizedName) }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    /// The chosen ones, then the familiar ones; a large group stays in the full list.
    private var top: [Entry] {
        let chosen = selection.count <= 6 ? selection : []
        return (chosen + model.familiarCountries.prefix(6).filter { !chosen.contains($0) }).map { Entry(country: $0, name: $0.localizedName) }
    }

    private func rows(_ entries: [Entry]) -> some View {
        ForEach(entries) { entry in
            let isChosen = selection.contains(entry.country)
            Button { toggle(entry.country) } label: {
                HStack(spacing: 12) {
                    Text(entry.country.flag).font(.title3).accessibilityHidden(true)
                    Text(entry.name).foregroundStyle(Palette.ink)
                    Spacer(minLength: 8)
                    if isChosen { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Palette.ink).accessibilityHidden(true) }
                }
                .contentShape(.rect)
            }
            .accessibilityAddTraits(isChosen ? .isSelected : [])
        }
    }

    private func toggle(_ country: CountryCode) {
        if limit == 1 { selection = [country]; dismiss(); return }
        if let i = selection.firstIndex(of: country) { selection.remove(at: i); return }
        if let limit, selection.count >= limit { selection.removeLast() }
        selection.append(country)
    }
}
