import SwiftUI
import ThresholdKit

/// One limit as a sheet, opened from Home, a widget or an alert.
struct RuleDetailView: View {
    var id: UUID
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            RuleDetailScreen(id: id)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
        }
    }
}

/// One limit in full. The Limits tab pushes it, `RuleDetailView` puts it in a sheet.
struct RuleDetailScreen: View {
    var id: UUID
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var editing: Rule?
    @State private var asksToDelete = false

    var body: some View {
        if let status = model.statuses.first(where: { $0.id == id }) {
            content(status.rule, status.evaluation)
        } else {
            ContentUnavailableView { Label("This limit no longer exists", systemImage: "gauge.with.needle") }
                .background(Palette.ground)
        }
    }

    private func content(_ rule: Rule, _ evaluation: RuleEvaluation) -> some View {
        let outlook = RuleOutlook(rule, evaluation, in: model)
        return List {
            Group {
                LimitSummarySection(outlook: outlook)
                Section {
                    LimitChart(rule: rule, evaluation: evaluation)
                } header: { Text("Days used").foregroundStyle(Palette.secondary) } footer: {
                    if evaluation.horizon != nil, !outlook.isReached { Text("The dashed line shows the count if you stay there from today.").foregroundStyle(Palette.secondary) }
                }
                LimitPlanner(rule: rule)
                LimitStaysSection(rule: rule, window: evaluation.window)
                if let preset = RuleCatalog.preset(rule.presetID) { PresetSourceSection(preset: preset) }
                Section {
                    Button(role: .destructive) { asksToDelete = true } label: { Text("Delete this limit") }
                        .confirmationDialog(Text("Delete this limit?"), isPresented: $asksToDelete, titleVisibility: .visible) {
                            Button(role: .destructive) { dismiss(); model.deleteRule(id) } label: { Text("Delete") }
                        } message: { Text("Your days stay as they are.") }
                } footer: { LimitDisclaimer() }
            }
            .listRowBackground(Palette.surface)
        }
        .contentMargins(.top, 12, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(Palette.ground)
        .navigationTitle(Text(verbatim: rule.displayName))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // The name can be long: it is whole in the first row.
            ToolbarItem(placement: .principal) { Text(rule.flags).accessibilityHidden(true) }
            ToolbarItem(placement: .primaryAction) { Button { editing = rule } label: { Text("Edit") } }
        }
        .sheet(item: $editing) { RuleEditorView(rule: $0) }
    }
}

struct LimitDisclaimer: View {
    var body: some View { Text("Most tax laws look at more than days. Threshold informs you, it does not advise you.").foregroundStyle(Palette.secondary) }
}

private struct LimitSummarySection: View {
    var outlook: RuleOutlook
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    var body: some View {
        let rule = outlook.rule, e = outlook.evaluation
        // The days themselves: the United States test gives those of past years a smaller weight.
        let open = model.ledger.records(in: e.window).count { $0.isToCheck && !Set($0.countries + $0.candidates).isDisjoint(with: rule.countries) }
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text(rule.displayName).font(.headline).foregroundStyle(Palette.ink)
                LimitHeadline(outlook.headline, size: 64)
                LimitBar(used: e.used, inferred: outlook.inferred, unchecked: e.unchecked, limit: e.limit, color: rule.color(in: model))
                Text(outlook.count).font(.headline).monospacedDigit().foregroundStyle(Palette.ink)
                ForEach([outlook.staying, outlook.comingBack].compactMap(\.self), id: \.self) { Text($0).foregroundStyle(Palette.ink) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 6)
            .accessibilityElement(children: .combine)
            if outlook.inferred > 0 { note("\(outlook.inferred) of these days are filled in between two known days.") }
            if let spread = outlook.spread {
                Button { router.sheet = .review } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(open) days to check").foregroundStyle(Palette.ink)
                            Text(spread).font(.subheadline).monospacedDigit().foregroundStyle(Palette.secondary)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondary).accessibilityHidden(true)
                    }
                }
            }
            LabeledContent { Text(period(e.window)).foregroundStyle(Palette.secondary) } label: { Text("Period") }
            LabeledContent { Text(rule.countingText).foregroundStyle(Palette.secondary) } label: { Text("A day counts") }
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.subheadline).foregroundStyle(Palette.secondary)
    }
    private func period(_ window: ClosedRange<Day>) -> String {
        (window.lowerBound.noonUTC..<window.upperBound.noonUTC).formatted(Date.IntervalFormatStyle(date: .abbreviated, time: .omitted, timeZone: .gmt))
    }
}

/// The stays whose days count in the window, newest first. A tap opens the first day.
private struct LimitStaysSection: View {
    var rule: Rule
    var window: ClosedRange<Day>
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var showsAll = false

    private struct Row: Identifiable {
        var stay: Stay
        var days: Int
        var unchecked: Int
        var id: String { stay.id }
    }
    private var rows: [Row] {
        model.ledger.stays(in: window).filter { rule.countries.contains($0.country) }.compactMap { stay in
            let first = max(stay.first, window.lowerBound), last = min(stay.last, window.upperBound)
            guard first <= last else { return nil }
            // With the midnight rule, the day of departure is in the stay but does not count.
            let days = model.ledger.records(in: first...last).filter {
                rule.counting == .midnight ? $0.countries.last == stay.country : $0.countries.contains(stay.country)
            }
            return days.isEmpty ? nil : Row(stay: Stay(country: stay.country, first: first, last: last), days: days.count, unchecked: days.count { $0.status == .unresolved })
        }
    }

    var body: some View {
        let rows = rows
        Section {
            if rows.isEmpty { Text("No day counts in this period yet.").foregroundStyle(Palette.secondary) }
            ForEach(showsAll ? rows[...] : rows.prefix(6)) { row in
                Button { router.sheet = .day(row.stay.first) } label: { label(row) }
                    .accessibilityHint(Text("Opens the first day of this stay"))
            }
            if rows.count > 6, !showsAll { Button { withAnimation { showsAll = true } } label: { Text("Show all the stays") } }
        } header: { Text("Stays that count").foregroundStyle(Palette.secondary) }
    }

    private func label(_ row: Row) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 4).fill(model.color(row.stay.country)).frame(width: 16, height: 16).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(dates(row.stay)).foregroundStyle(Palette.ink)
                if rule.countries.count > 1 { Text(row.stay.country.localizedName).font(.subheadline).foregroundStyle(Palette.secondary) }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(row.days) days")
                if row.unchecked > 0 { Text("\(row.unchecked) to check").font(.subheadline) }
            }
            .monospacedDigit().foregroundStyle(Palette.secondary)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
    private func dates(_ stay: Stay) -> String {
        guard stay.first < stay.last else { return stay.first.dated(from: model.today) }
        return (stay.first.noonUTC..<stay.last.noonUTC).formatted(Date.IntervalFormatStyle(date: .abbreviated, time: .omitted, timeZone: .gmt))
    }
}

/// What the law says, in two sentences, with its source.
struct PresetSourceSection: View {
    var preset: RulePreset

    var body: some View {
        Section {
            Text(preset.text).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
            Link(destination: preset.source) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Official source").foregroundStyle(Palette.ink)
                        Text(verbatim: preset.source.host() ?? "").font(.subheadline).foregroundStyle(Palette.secondary)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "arrow.up.forward").foregroundStyle(Palette.secondary).accessibilityHidden(true)
                }
            }
        } header: { Text("What the law says").foregroundStyle(Palette.secondary) } footer: {
            Text("Source read on \(preset.checked.formatted(.init().day().month(.wide).year())). The law may have changed since.").foregroundStyle(Palette.secondary)
        }
    }
}
