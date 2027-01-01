import SwiftUI
import ThresholdKit

/// The limits the app knows, as a sheet: those of the user's countries first, then all of them by kind.
struct RuleCatalogView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var own: Rule?
    @State private var path = Demo.screen == "preset" ? [Demo.argument] : []

    private struct Entry: Identifiable {
        var preset: RulePreset
        var title: String
        var country: String
        var id: String { preset.id }
    }

    var body: some View {
        let entries = RuleCatalog.presets.map { Entry(preset: $0, title: $0.title, country: countryName($0)) }
        NavigationStack(path: $path) {
            List {
                Group {
                    if search.isEmpty { browse(entries) } else { results(entries) }
                }
                .listRowBackground(Palette.surface)
            }
            .contentMargins(.top, 12, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(Palette.ground)
            .navigationTitle(Text("Add a limit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Country or limit"))
            .navigationDestination(for: String.self) { id in
                if let preset = RuleCatalog.preset(id) { PresetView(preset: preset) { dismiss() } }
            }
            .sheet(item: $own) { RuleEditorView(rule: $0) { dismiss() } }
        }
    }

    @ViewBuilder private func browse(_ entries: [Entry]) -> some View {
        let familiar = model.familiarCountries
        let near = familiar.flatMap { country in entries.filter { isNear($0.preset, country) } }
            .reduce(into: [Entry]()) { list, entry in if !list.contains(where: { $0.id == entry.id }) { list.append(entry) } }
        Section { ownButton }
        if !near.isEmpty { Section { rows(near) } header: { Text("Your countries").foregroundStyle(Palette.secondary) } }
        let rest = entries.filter { entry in !near.contains { $0.id == entry.id } }
        ForEach(RulePreset.Kind.allCases, id: \.self) { kind in
            let list = sorted(rest.filter { $0.preset.kind == kind })
            if !list.isEmpty { Section { rows(list) } header: { title(kind).foregroundStyle(Palette.secondary) } }
        }
    }

    @ViewBuilder private func results(_ entries: [Entry]) -> some View {
        let found = entries.filter { entry in
            entry.title.localizedStandardContains(search) || entry.country.localizedStandardContains(search)
                || entry.preset.template.countries.contains { $0.localizedName.localizedStandardContains(search) }
        }
        ForEach(RulePreset.Kind.allCases, id: \.self) { kind in
            let list = sorted(found.filter { $0.preset.kind == kind })
            if !list.isEmpty { Section { rows(list) } header: { title(kind).foregroundStyle(Palette.secondary) } }
        }
        Section { ownButton } header: {
            if found.isEmpty { Text("No limit has this name. You can make your own.") }
        }
    }

    private var ownButton: some View {
        Button { own = .blank(for: model.familiarCountries.first) } label: {
            Label { Text("Your own limit").foregroundStyle(Palette.ink) } icon: { Image(systemName: "slider.horizontal.3").foregroundStyle(Palette.ink) }
        }
    }

    private func rows(_ entries: [Entry]) -> some View {
        ForEach(entries) { entry in
            NavigationLink(value: entry.id) {
                HStack(spacing: 12) {
                    PresetFlag(preset: entry.preset).font(.title2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.title).foregroundStyle(Palette.ink)
                        Text(entry.preset.template.windowText).font(.subheadline).foregroundStyle(Palette.secondary)
                    }
                    if model.follows(entry.preset, for: nil) {
                        Spacer(minLength: 8)
                        Image(systemName: "checkmark").foregroundStyle(Palette.secondary).accessibilityLabel(Text("Already in your limits"))
                    }
                }
            }
        }
    }

    private func title(_ kind: RulePreset.Kind) -> Text {
        switch kind {
        case .tax: Text("Tax residence")
        case .visa: Text("Visits")
        case .residence: Text("Days to reach")
        }
    }
    private func isNear(_ preset: RulePreset, _ country: CountryCode) -> Bool {
        preset.flagged == country || (preset.flagged == RuleCatalog.europe && preset.template.countries.contains(country))
    }
    /// The presets of one country stay together, in the order of the catalog.
    private func sorted(_ entries: [Entry]) -> [Entry] {
        entries.enumerated().sorted { a, b in
            // The ones for every country or a whole area come first.
            let wide = (a.element.preset.template.countries.count != 1, b.element.preset.template.countries.count != 1)
            if wide.0 != wide.1 { return wide.0 }
            let order = a.element.country.localizedStandardCompare(b.element.country)
            return order == .orderedSame ? a.offset < b.offset : order == .orderedAscending
        }.map(\.element)
    }
    private func countryName(_ preset: RulePreset) -> String {
        preset.flagged == RuleCatalog.anywhere || preset.flagged == RuleCatalog.europe ? "" : preset.flagged.localizedName
    }
}

private struct PresetFlag: View {
    var preset: RulePreset
    var body: some View {
        Group {
            if preset.needsCountry { Image(systemName: "globe").foregroundStyle(Palette.ink) } else { Text(preset.flagged.flag) }
        }
        .accessibilityHidden(true)
    }
}

/// One preset: what it counts, what the user would have today, its source, and the button that adds it.
private struct PresetView: View {
    var preset: RulePreset
    var close: () -> Void
    @Environment(AppModel.self) private var model
    @State private var chosen: [CountryCode] = []

    private var country: CountryCode? { chosen.first ?? model.familiarCountries.first }

    var body: some View {
        let rule = preset.rule(for: country)
        let isAdded = model.follows(preset, for: country)
        List {
            Group {
                if preset.needsCountry {
                    Section {
                        NavigationLink {
                            LimitCountryPicker(selection: Binding(get: { [country].compactMap(\.self) }, set: { chosen = $0 }), limit: 1)
                        } label: {
                            LabeledContent { Text(country?.localizedName ?? "").foregroundStyle(Palette.secondary) } label: { Text("Country") }
                        }
                    }
                }
                if !rule.countries.isEmpty {
                    Section {
                        LimitCard(rule: rule, evaluation: RuleEngine.evaluate(rule, in: model.ledger, on: model.today)).padding(.vertical, 6)
                    } header: { Text("With your days so far").foregroundStyle(Palette.secondary) }
                }
                PresetSourceSection(preset: preset)
                Section {
                    LabeledContent { Text(rule.limitText).foregroundStyle(Palette.secondary) } label: { Text(rule.goal == .reach ? "Goal" : "Limit") }
                    LabeledContent { Text(rule.windowText).foregroundStyle(Palette.secondary) } label: { Text("Period") }
                    LabeledContent { Text(rule.countingText).foregroundStyle(Palette.secondary) } label: { Text("A day counts") }
                } header: { Text("How it counts").foregroundStyle(Palette.secondary) } footer: { LimitDisclaimer() }
            }
            .listRowBackground(Palette.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Palette.ground)
        .navigationTitle(Text(verbatim: preset.title))
        .navigationBarTitleDisplayMode(.inline)
        // The name can be long: it is whole in the card.
        .toolbar { if !rule.countries.isEmpty { ToolbarItem(placement: .principal) { Text(rule.flags).accessibilityHidden(true) } } }
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .safeAreaBar(edge: .bottom) {
            Button { model.save(rule); close() } label: {
                Text(isAdded ? "Already in your limits" : "Add this limit")
                    .fontWeight(.semibold)
                    .foregroundStyle(isAdded ? Palette.secondary : Palette.ground)
                    .frame(maxWidth: 480, minHeight: 36)
            }
            .buttonStyle(.glassProminent)
            .tint(Palette.ink)
            .disabled(isAdded || rule.countries.isEmpty)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }
}

#if DEBUG
#Preview {
    let model = AppModel.shared
    model.loadDemo()
    return RuleCatalogView().environment(model).environment(Router.shared)
}
#endif
