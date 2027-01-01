import SwiftUI
import ThresholdKit

extension Rule {
    /// The start of a limit of the user's own.
    static func blank(for country: CountryCode?) -> Rule {
        Rule(countries: [country].compactMap(\.self), window: .year(startMonth: 1, startDay: 1), limit: 182)
    }
}

/// Makes or changes a limit, with its present count on top.
struct RuleEditorView: View {
    /// What the sheet under this one does once the limit is saved.
    private let onSave: (() -> Void)?
    private let original: Rule
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Rule
    @State private var window: WindowDraft
    @FocusState private var isTyping: Bool

    init(rule: Rule, onSave: (() -> Void)? = nil) {
        original = rule
        self.onSave = onSave
        _draft = State(initialValue: rule)
        _window = State(initialValue: WindowDraft(rule.window))
    }

    /// Each kind keeps its own numbers, so that going from one to another and back loses nothing.
    private struct WindowDraft: Equatable {
        enum Kind: CaseIterable { case year, days, months, since, substantialPresence }
        var kind = Kind.year
        var month = 1, dayOfMonth = 1, days = 180, months = 12
        var since = Day.startOfYear(Day.today().year)

        init(_ window: Rule.Window) {
            switch window {
            case .year(let month, let day): kind = .year; self.month = month; dayOfMonth = day
            case .rolling(let days): kind = .days; self.days = days
            case .rollingMonths(let count): kind = .months; months = count
            case .since(let day): kind = .since; since = day
            case .substantialPresence: kind = .substantialPresence
            }
        }
        /// 2023 has no 29 February: a year cannot start on a day that is missing three years out of four.
        var daysInMonth: Int { Day(2023, month, 1).adding(months: 1).advanced(by: -1).dayOfMonth }
        var value: Rule.Window {
            switch kind {
            case .year: .year(startMonth: month, startDay: min(dayOfMonth, daysInMonth))
            case .days: .rolling(days: max(1, days))
            case .months: .rollingMonths(count: max(1, months))
            case .since: .since(since)
            case .substantialPresence: .substantialPresence
            }
        }
    }

    /// The rule as it would be saved.
    private var result: Rule {
        var rule = draft
        rule.window = window.value
        rule.name = rule.name.trimmingCharacters(in: .whitespacesAndNewlines)
        rule.alerts = Set(rule.alerts).sorted(by: >)
        // A name the app gave follows the country and the limit it speaks of.
        if let preset = RuleCatalog.preset(rule.presetID), preset.needsCountry, let country = original.countries.first, rule.name == RulePreset.genericName(country) {
            rule.name = rule.follows(preset) ? RulePreset.genericName(rule.countries[0]) : ""
        }
        // The name and the source of a preset must not stay on a rule that counts something else.
        if let preset = RuleCatalog.preset(rule.presetID), !rule.follows(preset) { rule.presetID = nil }
        return rule
    }
    private var isNew: Bool { !model.rules.contains { $0.id == original.id } }
    private var isValid: Bool { !draft.countries.isEmpty && draft.limit > 0 }

    var body: some View {
        let result = result
        NavigationStack {
            Form {
                Group {
                    Section {
                        if isValid {
                            LimitCard(rule: result, evaluation: RuleEngine.evaluate(result, in: model.ledger, on: model.today)).padding(.vertical, 6)
                        } else {
                            Text("Choose a country and a number of days to see your count.").foregroundStyle(Palette.secondary)
                        }
                    } footer: {
                        if original.presetID != nil, result.presetID == nil { Text("With these changes it is a limit of your own, without the official source.").foregroundStyle(Palette.secondary) }
                    }
                    Section {
                        NavigationLink {
                            LimitCountryPicker(selection: $draft.countries, limit: nil)
                        } label: {
                            LabeledContent { Text(countries).lineLimit(2).foregroundStyle(Palette.secondary) } label: { Text("Countries") }
                        }
                        LabeledContent {
                            TextField(text: $draft.name, prompt: Text(verbatim: placeholder)) { Text("Name") }.multilineTextAlignment(.trailing).focused($isTyping)
                        } label: { Text("Name") }
                    }
                    limitSection
                    windowSection
                    countingSection
                    alertsSection
                    Section { Toggle(isOn: $draft.isPinned) { Text("Show first on Home") }.tint(Palette.control) } footer: { Text("Only one limit can be first.").foregroundStyle(Palette.secondary) }
                }
                .listRowBackground(Palette.surface)
            }
            .tint(Palette.ink)
            .contentMargins(.top, 12, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(Palette.ground)
            .navigationTitle(isNew ? Text("New limit") : Text("Edit the limit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .cancel) { dismiss() } label: { Text("Cancel") } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { model.save(result); dismiss(); onSave?() } label: { Text("Save") }.disabled(!isValid)
                }
                // The number pad has no return key.
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button { isTyping = false } label: { Text("Done") } }
            }
            .interactiveDismissDisabled(result != original)
        }
    }

    private var countries: String { draft.countries.map(\.localizedName).formatted(.list(type: .and, width: .narrow)) }
    private var placeholder: String {
        var rule = result
        rule.name = ""
        return rule.countries.isEmpty ? String(localized: "Name") : rule.displayName
    }

    private var limitSection: some View {
        Section {
            Picker(selection: $draft.goal) {
                Text("Stay under a limit").tag(Rule.Goal.stayWithin)
                Text("Reach a number of days").tag(Rule.Goal.reach)
            } label: { Text("Goal") }
            LimitNumberField(title: draft.goal == .reach ? "Days to reach" : "Most days allowed", value: $draft.limit, range: 1...36_500).focused($isTyping)
        } footer: {
            if draft.goal == .stayWithin { Text("If a law says “from 183 days”, the most days allowed is 182.").foregroundStyle(Palette.secondary) }
        }
    }

    private var windowSection: some View {
        Section {
            Picker(selection: $window.kind) {
                Text("A year").tag(WindowDraft.Kind.year)
                Text("The last days").tag(WindowDraft.Kind.days)
                Text("The last months").tag(WindowDraft.Kind.months)
                Text("Since a date").tag(WindowDraft.Kind.since)
                Text("United States test").tag(WindowDraft.Kind.substantialPresence)
            } label: { Text("Period") }
            switch window.kind {
            case .year:
                Picker(selection: $window.month) {
                    ForEach(1...12, id: \.self) { Text(verbatim: Day(2023, $0, 1).formatted(.init().month(.wide))).tag($0) }
                } label: { Text("First month") }
                Picker(selection: Binding(get: { min(window.dayOfMonth, window.daysInMonth) }, set: { window.dayOfMonth = $0 })) {
                    ForEach(1...window.daysInMonth, id: \.self) { Text($0, format: .number).tag($0) }
                } label: { Text("First day") }
            case .days: LimitNumberField(title: "Number of days", value: $window.days, range: 1...36_500).focused($isTyping)
            case .months: LimitNumberField(title: "Number of months", value: $window.months, range: 1...1_200).focused($isTyping)
            case .since: LimitDayPicker(title: "First day", day: $window.since, range: Day(1950, 1, 1)...model.today)
            case .substantialPresence: EmptyView()
            }
        } footer: {
            switch window.kind {
            case .year: Text("The count starts again each year on this date.").foregroundStyle(Palette.secondary)
            case .days, .months: Text("The period moves with each day: the oldest day leaves it, and comes back to you.").foregroundStyle(Palette.secondary)
            case .since: Text("Every day from this date counts, with no end.").foregroundStyle(Palette.secondary)
            case .substantialPresence: Text("All the days of this year, a third of last year’s and a sixth of those of the year before.").foregroundStyle(Palette.secondary)
            }
        }
        .onChange(of: window.kind) { _, kind in
            guard kind == .substantialPresence else { return }
            draft.limit = 182
            draft.goal = .stayWithin
            draft.countries = [CountryCode("US")]
        }
    }

    private var countingSection: some View {
        Section {
            Picker(selection: $draft.counting) {
                Text("Any part of a day").tag(Rule.Counting.anyPart)
                Text("Where you are at midnight").tag(Rule.Counting.midnight)
            } label: { Text("A day counts") }
        } footer: {
            switch draft.counting {
            case .anyPart: Text("On the day you cross a border, both countries count.").foregroundStyle(Palette.secondary)
            case .midnight: Text("On the day you cross a border, only the country where you sleep counts.").foregroundStyle(Palette.secondary)
            }
        }
    }

    private var alertsSection: some View {
        Section {
            ForEach(Set([60, 30, 15, 7, 3, 0] + original.alerts).filter { $0 == 0 || $0 < max(draft.limit, 1) }.sorted(by: >), id: \.self) { days in
                Toggle(isOn: Binding(get: { draft.alerts.contains(days) }, set: { isOn in
                    draft.alerts.removeAll { $0 == days }
                    if isOn { draft.alerts.append(days) }
                })) { alertTitle(days) }
                    .tint(Palette.control)
            }
        } header: { Text("Alerts").foregroundStyle(Palette.secondary) } footer: {
            if !model.archive.settings.alertsEnabled { Text("Alerts are off. Turn them on in the settings.").foregroundStyle(Palette.secondary) }
        }
    }
    private func alertTitle(_ days: Int) -> Text {
        if days == 0 { return draft.goal == .reach ? Text("When the goal is reached") : Text("On the last day allowed") }
        return draft.goal == .reach ? Text("\(days) days before the goal") : Text("\(days) days before the limit")
    }
}

/// A number to type or to step. The binding follows each key, so the preview does too.
private struct LimitNumberField: View {
    var title: LocalizedStringKey
    @Binding var value: Int
    var range: ClosedRange<Int>
    @ScaledMetric private var width: CGFloat = 72

    var body: some View {
        LabeledContent {
            HStack(spacing: 12) {
                TextField(text: Binding(get: { value == 0 ? "" : String(value) }, set: { value = min(range.upperBound, Int($0.filter(\.isNumber).prefix(6)) ?? 0) })) { Text(title) }
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: width)
                Stepper(value: $value, in: range) { Text(title) }.labelsHidden()
            }
        } label: { Text(title) }
    }
}
