import SwiftUI
import ThresholdKit

/// The days nobody can place, one card per run, each settled with one tap.
struct ReviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var undos: [DaysUndo] = []

    var body: some View {
        let gaps = model.ledger.gaps()
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if !gaps.isEmpty {
                        Text("These days do not count yet. Say where you were, and your limits are exact again.")
                            .font(.subheadline).foregroundStyle(Palette.secondary).padding(.horizontal, 4)
                    }
                    ForEach(gaps, id: \.self) { gap in
                        GapCard(gap: gap) { answer(gap, parts: $0) }
                            .transition(.scale(scale: 0.94).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .overlay { if gaps.isEmpty { done.transition(.opacity) } }
            .background(Palette.ground.ignoresSafeArea())
            .navigationTitle("Days to check")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                if let last = undos.last {
                    UndoBar(label: last.label) {
                        withAnimation(.snappy) { last.restore(in: model); undos.removeLast() }
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .tint(Palette.ink)
        .sensoryFeedback(.success, trigger: undos.count) { old, new in new > old }
    }

    private var done: some View {
        ContentUnavailableView {
            Label("Every day has its place", systemImage: "checkmark.square.fill").foregroundStyle(Palette.ink)
        } description: {
            Text("Nothing to check. A new gap will show up here.").foregroundStyle(Palette.secondary)
        } actions: {
            Button(role: .confirm) { dismiss() }.buttonStyle(.glass)
        }
    }

    private func answer(_ gap: ClosedRange<Day>, parts: [GapPart]) {
        let dates = gap.formatted(year: gap.upperBound.year != model.today.year)
        let names = parts.compactMap { $0.countries.first?.localizedName }
        let label = names.count == 2 ? "\(String(localized: "\(names[0]), then \(names[1])")), \(dates)" : names.first.map { "\($0), \(dates)" } ?? String(localized: "Counts nowhere, \(dates)")
        let undo = DaysUndo(gap, label: label, in: model)
        withAnimation(.snappy) {
            for part in parts { model.setDays(part.days, to: part.countries) }
            undos.append(undo)
        }
    }
}

struct GapPart: Hashable {
    var days: ClosedRange<Day>
    var countries: [CountryCode]
}

private struct GapCard: View {
    var gap: ClosedRange<Day>
    var answer: ([GapPart]) -> Void
    @Environment(AppModel.self) private var model
    /// Days of the gap given to the first country; nil while the user has not asked to split.
    @State private var split: Int?
    @State private var choosing = false

    private var before: DayRecord { model.ledger[gap.lowerBound.advanced(by: -1)] }
    private var after: DayRecord { model.ledger[gap.upperBound.advanced(by: 1)] }
    private var candidates: [CountryCode] { model.ledger[gap.lowerBound].candidates }
    /// The countries on the two sides, when they differ.
    private var sides: (first: CountryCode, second: CountryCode)? {
        guard gap.length > 1 else { return nil }
        if let a = before.countries.last, let b = after.countries.first, a != b { return (a, b) }
        return candidates.count == 2 ? (candidates[0], candidates[1]) : nil
    }
    private var showsYear: Bool { gap.lowerBound.year != model.today.year }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) { dates; Spacer(minLength: 12); length }
                    VStack(alignment: .leading, spacing: 2) { dates; length }
                }
                Text(why).font(.subheadline).foregroundStyle(Palette.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if gap.length <= 126 { picture }
            if let split, let sides { splitter(split, sides) } else { answers }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface, in: .rect(cornerRadius: 24))
        .sheet(isPresented: $choosing) {
            CountrySheet(title: "Where were you?") { country in answer([GapPart(days: gap, countries: [country])]) }.tint(Palette.ink)
        }
    }

    private var dates: some View { Text(gap.formatted(year: showsYear)).font(.title3.weight(.semibold)).foregroundStyle(Palette.ink) }
    private var length: some View { Text("\(gap.length) days").font(.subheadline).monospacedDigit().foregroundStyle(Palette.secondary) }

    private var why: String {
        let from = gap.lowerBound.advanced(by: -1).formatted().unbroken, to = gap.upperBound.advanced(by: 1).formatted().unbroken
        guard let a = before.countries.last else { return String(localized: "Nothing was seen on these days.") }
        guard let b = after.countries.first else { return String(localized: "Nothing seen since \(from). You were \(a.located) then.") }
        if a == b { return String(localized: "You were \(a.located) before and after, but nothing was seen in between.") }
        return String(localized: "You were \(a.located) on \(from) and \(b.located) on \(to). Nothing says when you moved.")
    }

    /// The gap with a few days on each side, and the split as it would be.
    private var picture: some View {
        let range = gap.lowerBound.advanced(by: -3)...min(gap.upperBound.advanced(by: 3), max(model.today, gap.upperBound))
        let records = stride(from: range.lowerBound, through: range.upperBound, by: 1).map { day in
            guard let split, let sides, gap.contains(day) else { return model.ledger[day] }
            return DayRecord(day: day, status: .observed, countries: [gap.lowerBound.distance(to: day) < split ? sides.first : sides.second])
        }
        let columns = min(range.length, 18)
        return Mosaic(ledger: Ledger(records: records), range: range, colors: model.colors, columns: columns, today: model.today)
            .frame(maxWidth: CGFloat(columns) * 18 - 3)
    }

    private var answers: some View {
        FlowLayout(spacing: 8) {
            ForEach(candidates, id: \.self) { country in
                Button { answer([GapPart(days: gap, countries: [country])]) } label: {
                    Text(verbatim: "\(country.flag) \(country.localizedName)").fontWeight(.semibold)
                }
                .accessibilityLabel(Text("I was \(country.located)"))
            }
            if sides != nil {
                Button("Split at a date") { withAnimation(.snappy) { split = (gap.length + 1) / 2 } }
            }
            Button("Another country") { choosing = true }
            Button("Count nowhere") { answer([GapPart(days: gap, countries: [])]) }
        }
        .buttonStyle(.bordered)
        .foregroundStyle(Palette.ink)
    }

    private func splitter(_ count: Int, _ sides: (first: CountryCode, second: CountryCode)) -> some View {
        let last = gap.lowerBound.advanced(by: count - 1), counts = 1...(gap.length - 1)
        return VStack(alignment: .leading, spacing: 12) {
            Stepper(value: Binding(get: { count }, set: { new in withAnimation(.snappy) { split = min(max(new, counts.lowerBound), counts.upperBound) } }), in: counts) {
                Text("\(sides.first.localizedName) until \(last.formatted()), then \(sides.second.localizedName)")
                    .font(.callout.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.ink).contentTransition(.numericText())
            }
            // One day at a time is slow in a long gap.
            if gap.length > 10 {
                Slider(value: Binding(get: { Double(count) }, set: { split = Int($0.rounded()) }), in: Double(counts.lowerBound)...Double(counts.upperBound), step: 1) {
                    Text("Last day in the first country")
                }
                .tint(Palette.control)
                .accessibilityValue(Text(last.formatted()))
            }
            HStack(spacing: 8) {
                Button { answer([GapPart(days: gap.lowerBound...last, countries: [sides.first]), GapPart(days: last.advanced(by: 1)...gap.upperBound, countries: [sides.second])]) } label: {
                    Text("Keep this split").fontWeight(.semibold).foregroundStyle(Palette.ground)
                }
                .buttonStyle(.borderedProminent)
                Button("Back") { withAnimation(.snappy) { split = nil } }.buttonStyle(.bordered)
            }
        }
        .sensoryFeedback(.selection, trigger: count)
    }
}
