import SwiftUI
import ThresholdKit

/// The mosaic of a year, to read with a finger: a tap opens a day; a finger that rests, then slides, shows a label above
/// the square and opens the last one. A quick swipe belongs to the pages of the years.
struct YearMosaic: View {
    var year: Int
    var highlighted: CountryCode?
    /// The squares come one after the other the first time.
    var unfolds = true

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reveal = 0.0
    @State private var scrubbed: Day?
    @State private var size = CGSize(width: 1, height: 1)
    @State private var label = CGSize.zero
    /// The day VoiceOver is on.
    @State private var cursor: Day?

    private var width: CGFloat { size.width }
    private var range: ClosedRange<Day> { Day.startOfYear(year)...Day.endOfYear(year) }
    /// Multiples of seven, so that a column is always the same day of the week.
    private var columns: Int { sizeClass == .regular ? 28 : 21 }
    private func mosaic(selected: Day? = nil) -> Mosaic {
        Mosaic(ledger: model.ledger, range: range, colors: model.colors, columns: columns, today: model.today,
               highlighted: highlighted.map { [$0] }, selected: selected, reveal: reveal)
    }

    // Cut in small pieces: as one chain, the type checker gives up.
    var body: some View {
        touchable
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("The days of \(String(year)), one square each"))
            .accessibilityValue(Text(reading))
            .accessibilityHint(Text("Swipe up or down to read day by day"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAdjustableAction(read)
            .accessibilityAction { open(cursor ?? lastDay) }
            .accessibilityAction(named: Text("Next country")) { jump(1) }
            .accessibilityAction(named: Text("Previous country")) { jump(-1) }
    }
    private var reading: String {
        if let cursor { return spoken(cursor) }
        return summary
    }
    private var touchable: some View {
        squares
            .contentShape(.rect)
            .gesture(ScrubGesture(hold: 0.2, sideways: false) { phase, point in touch(phase, at: point) })
            .onGeometryChange(for: CGSize.self, of: { $0.size }, action: { size = $0 })
            .sensoryFeedback(trigger: scrubbed) { _, new in new == nil ? nil : .selection }
            .onAppear(perform: show)
            .onChange(of: year) { cursor = nil }
    }
    private var squares: some View {
        ZStack {
            mosaic(selected: scrubbed).id(highlighted).transition(.opacity)
        }
        .overlay(alignment: .topLeading) { months }
        .overlay(alignment: .topLeading) { loupe }
    }

    private func show() {
        guard reveal == 0 else { return }
        withAnimation(reduceMotion || !unfolds ? nil : Animation.easeOut(duration: 1.1).delay(0.15)) { reveal = 1 }
    }
    private func read(_ direction: AccessibilityAdjustmentDirection) {
        let forward = direction == .increment
        guard let now = cursor else { cursor = forward ? firstDay : lastDay; return }
        let next: Day = now.advanced(by: forward ? 1 : -1)
        cursor = Swift.min(Swift.max(next, range.lowerBound), lastDay)
    }

    /// The initial of each month, in the margin of the line where it starts.
    private var months: some View {
        let mosaic = mosaic()
        return ZStack(alignment: .topLeading) {
            ForEach(1...12, id: \.self) { month in
                let first = Day(year, month, 1), rect = mosaic.rect(of: first, width: width)
                Text(first.formatted(.init().month(.narrow)))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.secondary)
                    .fixedSize()
                    .frame(width: 14, height: rect.height)
                    .offset(x: -18, y: rect.minY)
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private var loupe: some View {
        if let day = scrubbed {
            let record = model.ledger[day], rect = mosaic().rect(of: day, width: width)
            HStack(spacing: 10) {
                Mosaic(ledger: model.ledger, range: day...day, colors: model.colors, columns: 1).frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(day.formatted(.init().weekday(.abbreviated).day().month(.wide))).font(.footnote).foregroundStyle(Palette.secondary)
                    Text(verbatim: ([record.spoken(today: model.today)] + record.countries.map(\.flag)).joined(separator: " "))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ink)
                }
                .lineLimit(1)
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .glassEffect(.regular.tint(Palette.surface.opacity(0.85)), in: .rect(cornerRadius: 18)) // The squares behind must not show through the words.
            .fixedSize()
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { label = $0 }
            .offset(x: min(max(rect.midX - label.width / 2, 0), max(0, width - label.width)), y: rect.minY - label.height - 26)
            .allowsHitTesting(false)
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
        }
    }

    private func touch(_ phase: ScrubGesture.Phase, at point: CGPoint) {
        let day = mosaic().day(at: point, width: width)
        switch phase {
        case .tapped: if let day { open(day) }
        case .began: withAnimation(.snappy(duration: 0.18)) { scrubbed = day }
        case .moved:
            // Sliding well away from the squares is the way to open nothing.
            if point.y < -40 || point.y > size.height + 40 { scrubbed = nil } else if let day, day != scrubbed { scrubbed = day }
        case .ended:
            if let scrubbed { open(scrubbed) }
            withAnimation(.snappy(duration: 0.18)) { scrubbed = nil }
        case .cancelled: withAnimation(.snappy(duration: 0.18)) { scrubbed = nil }
        }
    }
    private func open(_ day: Day) { if day <= model.today { router.sheet = .day(day) } }

    // MARK: VoiceOver

    private var firstDay: Day { min(max(range.lowerBound, model.ledger.first ?? range.lowerBound), lastDay) }
    private var lastDay: Day { min(range.upperBound, model.today) }
    private func spoken(_ day: Day) -> String {
        [day.formatted(.init().weekday(.wide).day().month(.wide)), model.ledger[day].spoken(today: model.today)].formatted(.list(type: .and, width: .narrow))
    }
    private var summary: String {
        model.ledger.tallies(in: range).filter { $0.value.days > 0 }.sorted { ($1.value.days, $0.key) < ($0.value.days, $1.key) }
            .map { String(localized: "\($0.key.localizedName): \($0.value.days) days") }.formatted(.list(type: .and, width: .narrow))
    }
    /// Moves to the next day in another country than the present one.
    private func jump(_ step: Int) {
        let start = cursor ?? (step > 0 ? firstDay : lastDay), country = model.ledger[start].countries.last
        var day = start
        while (firstDay...lastDay).contains(day), model.ledger[day].countries.last == country { day = day.advanced(by: step) }
        cursor = min(max(day, firstDay), lastDay)
    }
}

/// The countries of the year with their days. A tap keeps one in colour.
struct YearLegend: View {
    var range: ClosedRange<Day>
    @Binding var highlighted: CountryCode?
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .body) private var square: CGFloat = 13

    var body: some View {
        let tallies = model.ledger.tallies(in: range).filter { $0.value.days > 0 }.sorted { ($1.value.days, $0.key) < ($0.value.days, $1.key) }
        FlowLayout(spacing: 18, lineSpacing: 0) {
            ForEach(tallies, id: \.key) { country, tally in
                let faded = highlighted != nil && highlighted != country
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { highlighted = highlighted == country ? nil : country }
                } label: {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: square * 0.24).fill(model.color(country)).frame(width: square, height: square)
                        Text(country.localizedName)
                        Text(tally.days, format: .number).bold().monospacedDigit().contentTransition(.numericText(value: Double(tally.days)))
                    }
                    .font(.callout)
                    .foregroundStyle(Palette.ink)
                    .opacity(faded ? 0.45 : 1)
                    .padding(.vertical, 7)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("\(country.localizedName): \(tally.days) days"))
                .accessibilityHint(Text("Shows only this country in the mosaic"))
                .accessibilityAddTraits(highlighted == country ? [.isButton, .isSelected] : .isButton)
            }
        }
        .animation(.snappy, value: tallies.map(\.value.days))
        .sensoryFeedback(.selection, trigger: highlighted)
    }
}
