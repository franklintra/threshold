import SwiftUI
import ThresholdKit

struct CalendarView: View {
    private enum Mode: Hashable { case days, stays }
    @Environment(AppModel.self) private var model
    @State private var mode = Demo.screen == "stays" ? Mode.stays : .days
    @State private var selecting = false
    /// The month to scroll to, by the number of its first day.
    @State private var target = Demo.screen == "months" ? Day(Demo.argument)?.number : nil

    var body: some View {
        NavigationStack {
            Group {
                switch mode {
                case .days: MonthsView(selecting: $selecting, target: $target)
                case .stays: StaysList { day in target = Day(day.year, day.month, 1).number; mode = .days }
                }
            }
            .background(Palette.ground.ignoresSafeArea())
            .navigationTitle("Calendar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Show", selection: $mode) {
                        Text("Days").tag(Mode.days)
                        Text("Stays").tag(Mode.stays)
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
                if mode == .days {
                    if !selecting, model.years.count > 1 { ToolbarItem(placement: .topBarLeading) { yearMenu } }
                    ToolbarItem(placement: .topBarTrailing) {
                        if selecting {
                            Button(role: .close) { withAnimation(.snappy) { selecting = false } }
                        } else {
                            Button("Select") { withAnimation(.snappy) { selecting = true } }
                        }
                    }
                }
            }
            .onChange(of: mode) { selecting = false }
        }
        .tint(Palette.ink)
    }

    private var yearMenu: some View {
        Menu("Go to a year", systemImage: "calendar.day.timeline.left") {
            ForEach(model.years, id: \.self) { year in
                Button { target = (year == model.today.year ? Day(year, model.today.month, 1) : Day(year, 1, 1)).number } label: { Text(verbatim: String(year)) }
            }
        }
    }
}

/// The months one above the other, the present one at the bottom, where the screen opens.
private struct MonthsView: View {
    @Binding var selecting: Bool
    @Binding var target: Int?
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var selected: ClosedRange<Day>?
    /// The day where a slide started.
    @State private var anchor: Day?
    @State private var choosing = false
    @State private var undo: DaysUndo?
    /// Years added above the first known day, to fill in by hand.
    @State private var extraYears = 0
    /// Where the visible months are on the screen. Not observed: only the gesture reads it, and it changes while the list scrolls.
    @State private var frames = MonthFrames()

    private final class MonthFrames { var all: [Int: CGRect] = [:] }

    private var months: [Day] {
        let today = model.today, oldest = min(model.ledger.first ?? today, today.adding(months: -11))
        var month = Day(oldest.year - extraYears, oldest.month, 1), months: [Day] = []
        while month <= today { months.append(month); month = month.adding(months: 1) }
        return months
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 26) {
                    Button("Show an earlier year", systemImage: "chevron.up") {
                        let top = months.first?.number
                        extraYears += 1
                        // Stay on the same month, or the list would jump to the new top.
                        Task { if let top { proxy.scrollTo(top, anchor: .top) } }
                    }
                    .buttonStyle(.glass)
                    .frame(maxWidth: .infinity)
                    ForEach(months, id: \.number) { month($0).id($0.number) }
                    MarkLegend(model.ledger.records)
                }
                .padding(.horizontal, 16).padding(.vertical, 20)
                .frame(maxWidth: 640)
                .contentShape(.rect)
                .gesture(ScrubGesture(hold: selecting ? 0.15 : 0.35, sideways: selecting, global: true) { phase, point in touch(phase, at: point) })
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.bottom)
            .onChange(of: target, initial: true) {
                guard let target else { return }
                // The first year may start after January: then its first month is the one to show.
                let month = max(target, months.first?.number ?? target)
                // On the first display the list has no size yet: one turn later it does.
                Task { proxy.scrollTo(month, anchor: .top); self.target = nil }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { weekdays }
        .safeAreaInset(edge: .bottom) { bar }
        .sensoryFeedback(.selection, trigger: selected)
        .onChange(of: selecting) { if selecting { undo = nil } else { selected = nil; anchor = nil } }
        .sheet(isPresented: $choosing) {
            CountrySheet(title: "Where were you?") { country in apply([country]) }.tint(Palette.ink)
        }
    }

    private var weekdays: some View {
        let symbols = Calendar.current.veryShortStandaloneWeekdaySymbols, first = Calendar.current.firstWeekday - 1
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                Text(verbatim: symbols[(first + i) % 7]).font(.caption.weight(.medium)).foregroundStyle(Palette.secondary).frame(maxWidth: .infinity)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 16).padding(.vertical, 6)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        .background(Palette.ground)
        .overlay(alignment: .bottom) { Palette.line.frame(height: 1) }
        .accessibilityHidden(true)
    }

    private func month(_ first: Day) -> some View {
        let layout = MonthLayout(first: first)
        let tallies = model.ledger.tallies(in: first...first.advanced(by: layout.length - 1)).filter { $0.value.days > 0 }.sorted { ($1.value.days, $0.key) < ($0.value.days, $1.key) }
        return VStack(alignment: .leading, spacing: 2) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    title(first)
                    Spacer(minLength: 0)
                    ForEach(tallies.prefix(4), id: \.key) { country, tally in
                        Text(verbatim: "\(country.flag) \(tally.days)").font(.subheadline).monospacedDigit().foregroundStyle(Palette.secondary)
                            .accessibilityLabel(Text("\(country.localizedName): \(tally.days) days"))
                    }
                }
                title(first)
            }
            MonthGrid(layout: layout, ledger: model.ledger, colors: model.colors, today: model.today, selected: selected) { tap($0) }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames.all[first.number] = $0 }
                .onDisappear { frames.all[first.number] = nil }
        }
    }
    private func title(_ first: Day) -> some View {
        let style = Date.FormatStyle(capitalizationContext: .beginningOfSentence).month(.wide)
        return Text(first.formatted(first.year == model.today.year ? style : style.year()))
            .font(.title3.weight(.semibold)).foregroundStyle(Palette.ink).lineLimit(1).fixedSize()
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Selection

    private func day(at point: CGPoint) -> Day? {
        for (number, frame) in frames.all where frame.contains(point) {
            let day = MonthLayout(first: Day(number: number)).day(at: CGPoint(x: point.x - frame.minX, y: point.y - frame.minY), in: frame.size)
            return day.flatMap { $0 <= model.today ? $0 : nil }
        }
        return nil
    }
    private func touch(_ phase: ScrubGesture.Phase, at point: CGPoint) {
        let day = day(at: point)
        switch phase {
        case .tapped: if let day { tap(day) }
        case .began:
            guard let day else { return }
            if !selecting { withAnimation(.snappy) { selecting = true } }
            anchor = day
            selected = day...day
        case .moved: if let day, let anchor { selected = min(day, anchor)...max(day, anchor) }
        case .ended, .cancelled: anchor = nil
        }
    }
    private func tap(_ day: Day) {
        guard day <= model.today else { return }
        guard selecting else { router.sheet = .day(day); return }
        if let old = selected, old.length == 1 { selected = min(day, old.lowerBound)...max(day, old.lowerBound) } else { selected = day...day }
    }
    private func apply(_ countries: [CountryCode]?) {
        guard let days = selected else { return }
        let dates = days.formatted(year: days.upperBound.year != model.today.year)
        let label = countries.map { $0.first.map { "\($0.localizedName), \(dates)" } ?? String(localized: "Counts nowhere, \(dates)") } ?? dates
        let old = DaysUndo(days, label: label, in: model)
        if let countries { model.setDays(days, to: countries) } else { model.clearOverrides(days) }
        withAnimation(.snappy) { selecting = false }
        // After `selecting`, whose change clears the bar.
        Task { withAnimation(.snappy) { undo = old } }
    }

    @ViewBuilder private var bar: some View {
        if selecting {
            VStack(alignment: .leading, spacing: 10) {
                if let selected {
                    Text("\(selected.formatted(year: selected.upperBound.year != model.today.year)), \(selected.length) days")
                        .font(.headline).monospacedDigit().contentTransition(.numericText())
                    FlowLayout(spacing: 8) {
                        Button("Choose the country", systemImage: "flag") { choosing = true }.buttonStyle(.bordered)
                        Button("Count nowhere") { apply([]) }.buttonStyle(.bordered)
                        if model.archive.overrides.contains(where: { selected.contains($0.day) }) {
                            Button("Go back to what the phone saw") { apply(nil) }.buttonStyle(.bordered)
                        }
                    }
                } else {
                    Text("Touch the first day, then the last one. You can also slide over the days.").font(.subheadline)
                }
            }
            .foregroundStyle(Palette.ink)
            .padding(18)
            .frame(maxWidth: 560, alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: 28))
            .padding(.horizontal, 16).padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if let undo {
            UndoBar(label: undo.label) { undo.restore(in: model); withAnimation(.snappy) { self.undo = nil } }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: undo) {
                    try? await Task.sleep(for: .seconds(8))
                    if !Task.isCancelled { withAnimation(.snappy) { self.undo = nil } }
                }
        }
    }
}
