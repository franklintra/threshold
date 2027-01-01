import SwiftUI
import ThresholdKit

struct LimitsStep: View {
    let finish: () -> Void
    @State private var suggestions: [LimitSuggestion] = []
    @State private var chosen: Set<String> = []
    /// Once the user has touched a switch, the list no longer changes under the finger.
    @State private var isTouched = false
    @State private var isFinishing = false
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        OnboardingPage(title: "Choose the limits to watch",
                       text: "Threshold can warn you before you reach one, if you allow notifications. You can change these limits and add others later.",
                       primary: chosen.isEmpty ? .init(title: "Start counting") { end(withAlerts: false) }
                           : .init(title: "Turn on alerts and start", isBusy: isFinishing) { end(withAlerts: true) },
                       secondary: chosen.isEmpty ? nil : .init(title: "Start without alerts") { end(withAlerts: false) }) {
            if !suggestions.isEmpty {
                VStack(spacing: 14) {
                    ForEach(suggestions) { suggestion in
                        if suggestion.id != suggestions.first?.id { Divider() }
                        Toggle(isOn: binding(suggestion.id)) { label(suggestion) }.tint(Palette.control)
                    }
                }
                .onboardingCard()
            }
            OnboardingHint(symbol: "info.circle", text: "Most tax laws look at more than days. Threshold informs you, it does not advise you.").font(.subheadline)
        }
        .onAppear(perform: suggest)
        .onChange(of: model.photoScan) { if case .finished = model.photoScan { suggest() } }
    }

    private func label(_ suggestion: LimitSuggestion) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if !typeSize.isAccessibilitySize { Text(verbatim: suggestion.country.flag).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: suggestion.rule.displayName).font(.headline)
                Group {
                    if let preset = suggestion.preset { Text(LocalizedStringKey(preset.summary)) } else { Text("\(suggestion.rule.limit) days per calendar year") }
                }
                .font(.subheadline).foregroundStyle(Palette.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func binding(_ id: String) -> Binding<Bool> {
        Binding { chosen.contains(id) } set: { on in
            isTouched = true
            if on { chosen.insert(id) } else { chosen.remove(id) }
        }
    }

    private func suggest() {
        guard !isTouched else { return }
        suggestions = LimitSuggestion.list(for: model)
        // Only the country the user is really in is chosen beforehand; the others are for them to decide.
        chosen = Set(suggestions.prefix(1).filter { $0.country == model.presence?.country }.map(\.id))
    }

    private func end(withAlerts: Bool) {
        guard !isFinishing else { return }
        isFinishing = true
        Task {
            for suggestion in suggestions where chosen.contains(suggestion.id) { model.save(suggestion.rule) }
            // On even after a refusal: the settings then say what blocks the alerts, and allowing notifications is enough.
            if withAlerts {
                await model.requestNotifications()
                model.setAlerts(true)
            }
            finish()
        }
    }
}

/// A limit worth proposing to someone who was in `country`.
struct LimitSuggestion: Identifiable {
    var country: CountryCode
    var preset: RulePreset?
    var rule: Rule
    var id: String { preset?.id ?? "183-\(country.rawValue)" }

    /// Three at most: one for the present country, then for the countries with the most days in two years, then second ones.
    @MainActor static func list(for model: AppModel, limit: Int = 3) -> [LimitSuggestion] {
        let tallies = model.ledger.tallies(in: model.today.advanced(by: -730)...model.today)
        // Under ten days in two years is a holiday, not a limit to watch.
        let visited = tallies.filter { $0.value.days >= 10 }.sorted { ($1.value.days, $0.key) < ($0.value.days, $1.key) }.map(\.key)
        var countries = [model.presence?.country].compactMap { $0 } + visited
        countries.removeAll { $0 == .internationalWaters }
        // With no day at all, the region of the phone is a fair first proposal.
        if countries.isEmpty, let region = Locale.current.region?.identifier, region.count == 2 { countries = [CountryCode(region)] }

        let choices = countries.map(all)
        var list: [LimitSuggestion] = []
        for round in 0..<(choices.map(\.count).max() ?? 0) {
            for choice in choices where round < choice.count && list.count < limit {
                let new = choice[round]
                let isKnown = model.rules.contains { $0.presetID == new.rule.presetID && $0.countries == new.rule.countries }
                if !isKnown, !list.contains(where: { $0.id == new.id }) { list.append(new) }
            }
        }
        return list
    }

    /// The presets of a country, tax first. Goals and rules from a date need an answer from the user, so they stay in the catalog.
    private static func all(for country: CountryCode) -> [LimitSuggestion] {
        let kinds = [RulePreset.Kind.tax, .visa, .residence]
        let presets = RuleCatalog.presets.filter {
            if case .since = $0.template.window { return false }
            return $0.template.goal == .stayWithin && $0.template.countries.contains(country)
        }
        var found = kinds.flatMap { kind in presets.filter { $0.kind == kind } }.map { preset in
            var rule = preset.template
            rule.id = UUID()
            rule.presetID = preset.id
            return LimitSuggestion(country: country, preset: preset, rule: rule)
        }
        if found.first?.preset?.kind != .tax { found.insert(LimitSuggestion(country: country, rule: RuleCatalog.generic183(country)), at: 0) }
        return found
    }
}
