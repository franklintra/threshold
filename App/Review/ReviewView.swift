import SwiftUI
import ThresholdKit

/// The days that nothing proves, one card per run. Each card starts with the most likely answer, and one tap confirms or corrects it.
struct ReviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var undos: [DaysUndo] = []

    var body: some View {
        let gaps = model.ledger.gaps(), guessed = gaps.filter { model.ledger[$0.lowerBound].counts }
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if !gaps.isEmpty {
                        Text("These days count for the most likely country. Confirm it, or say where you were.")
                            .font(.subheadline).foregroundStyle(Palette.secondary).padding(.horizontal, 4)
                    }
                    ForEach(gaps, id: \.self) { gap in
                        GapCard(gap: gap) { answer(gap, $0) }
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
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                if guessed.count > 1 { ToolbarItem(placement: .topBarTrailing) { Button("Confirm all") { confirmAll(guessed) } } }
            }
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

    private func answer(_ gap: ClosedRange<Day>, _ days: [DayOverride]) {
        let dates = gap.formatted(year: gap.upperBound.year != model.today.year), names = [days.first?.countries.first, days.last?.countries.last].compactMap { $0?.localizedName }
        let label = names.count < 2 ? String(localized: "Counts nowhere, \(dates)")
            : names[0] == names[1] ? "\(names[0]), \(dates)" : "\(String(localized: "\(names[0]), then \(names[1])")), \(dates)"
        let undo = DaysUndo(gap, label: label, in: model)
        withAnimation(.snappy) {
            model.replaceOverrides(gap, with: days)
            undos.append(undo)
        }
    }
    private func confirmAll(_ gaps: [ClosedRange<Day>]) {
        let count = gaps.reduce(0) { $0 + $1.length }
        withAnimation(.snappy) { if let undo = model.confirm(gaps, label: String(localized: "\(count) days confirmed")) { undos.append(undo) } }
    }
}

private struct GapCard: View {
    var gap: ClosedRange<Day>
    var answer: ([DayOverride]) -> Void
    @Environment(AppModel.self) private var model
    /// The day of the journey, once the user moved it.
    @State private var moved: Day?
    @State private var isMoving = false
    @State private var choosing = false

    private var before: DayRecord { model.ledger[gap.lowerBound.advanced(by: -1)] }
    private var after: DayRecord { model.ledger[gap.upperBound.advanced(by: 1)] }
    private var records: ArraySlice<DayRecord> { model.ledger.records(in: gap) }
    private var candidates: [CountryCode] { model.ledger[gap.lowerBound].candidates }
    private var showsYear: Bool { gap.lowerBound.year != model.today.year }
    /// The country of a photo that contradicts the days around it.
    private var photo: Sighting? {
        let countries = model.loneCountries(on: gap.lowerBound)
        return countries.isEmpty ? nil : model.sightings(on: gap.lowerBound).first { countries.contains($0.country) }
    }
    /// The two countries of a gap that holds a journey, and the day where it is for now.
    private var journey: (from: CountryCode, to: CountryCode, day: Day)? {
        guard photo == nil, let a = records.first?.countries.first, let b = records.last?.countries.last, a != b else { return nil }
        return (a, b, moved ?? records.first { $0.countries.count > 1 }?.day ?? gap.lowerBound)
    }

    /// What "Confirm" writes: a day for each day of the gap.
    private var chosen: [DayOverride] {
        guard let journey, moved != nil else { return records.map { DayOverride(day: $0.day, countries: $0.countries) } }
        return all { $0 < journey.day ? [journey.from] : $0 == journey.day ? [journey.from, journey.to] : [journey.to] }
    }
    private func all(_ countries: (Day) -> [CountryCode]) -> [DayOverride] {
        stride(from: gap.lowerBound, through: gap.upperBound, by: 1).map { DayOverride(day: $0, countries: countries($0)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) { dates; Spacer(minLength: 12); length }
                    VStack(alignment: .leading, spacing: 2) { dates; length }
                }
                HStack(alignment: .top, spacing: 12) {
                    Text(why).font(.subheadline).foregroundStyle(Palette.secondary)
                    if let photo { Spacer(minLength: 0); PhotoThumbnail(assetID: photo.assetID) }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if gap.length <= 126 { picture }
            if isMoving, let journey { mover(journey.day) } else { answers }
            if records.contains(where: \.counts) {
                HStack(spacing: 8) {
                    Button { answer(chosen) } label: { Text("Confirm").fontWeight(.semibold).foregroundStyle(Palette.ground) }.buttonStyle(.borderedProminent)
                    if isMoving { Button("Back") { withAnimation(.snappy) { moved = nil; isMoving = false } }.buttonStyle(.bordered) }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface, in: .rect(cornerRadius: 24))
        .sheet(isPresented: $choosing) {
            CountrySheet(title: "Where were you?") { country in answer(all { _ in [country] }) }.tint(Palette.ink)
        }
    }

    private var dates: some View { Text(gap.formatted(year: showsYear)).font(.title3.weight(.semibold)).foregroundStyle(Palette.ink) }
    private var length: some View { Text("\(gap.length) days").font(.subheadline).monospacedDigit().foregroundStyle(Palette.secondary) }

    private var why: String {
        if let photo {
            let count = stride(from: gap.lowerBound, through: gap.upperBound, by: 1).reduce(0) { $0 + model.sightings(on: $1).count { $0.country == photo.country } }
            return count > 1 ? String(localized: "\(count) photos put you \(photo.country.located). Were they yours?") : String(localized: "A single photo puts you \(photo.country.located). Was it yours?")
        }
        let from = gap.lowerBound.advanced(by: -1).formatted().unbroken, to = gap.upperBound.advanced(by: 1).formatted().unbroken
        guard let a = before.countries.last else { return String(localized: "Nothing was seen on these days.") }
        guard let b = after.countries.first else { return String(localized: "Nothing seen since \(from). You were \(a.located) then.") }
        if a == b { return String(localized: "You were \(a.located) before and after, but nothing was seen in between.") }
        return String(localized: "You were \(a.located) on \(from) and \(b.located) on \(to). Nothing says when you moved.")
    }

    /// The gap with a few days on each side, and the journey where the user puts it.
    private var picture: some View {
        let range = gap.lowerBound.advanced(by: -3)...min(gap.upperBound.advanced(by: 3), max(model.today, gap.upperBound))
        let mine = Dictionary(uniqueKeysWithValues: chosen.map { ($0.day, $0.countries) })
        let records = stride(from: range.lowerBound, through: range.upperBound, by: 1).map { day in
            var record = model.ledger[day]
            if let countries = mine[day] { record.countries = countries; record.assumed = countries }
            return record
        }
        let columns = min(range.length, 18)
        return Mosaic(ledger: Ledger(records: records), range: range, colors: model.colors, columns: columns, today: model.today)
            .frame(maxWidth: CGFloat(columns) * 18 - 3)
    }

    /// The chosen answer first, as it is now; each of the others is one tap.
    private var answers: some View {
        FlowLayout(spacing: 8) {
            if let record = records.first, let country = record.countries.last {
                Button { answer(chosen) } label: { Label { Text(verbatim: title(country)) } icon: { Image(systemName: "checkmark") }.fontWeight(.semibold) }
                    .overlay { Capsule().strokeBorder(Palette.ink, lineWidth: 2) }
                    .accessibilityAddTraits(.isSelected)
            }
            ForEach(others, id: \.self) { country in
                Button { answer(all { photo == nil ? [country] : model.countries(on: $0, trusting: country) }) } label: {
                    Text(verbatim: photo == nil ? "\(country.flag) \(country.localizedName)" : String(localized: "Yes, I was \(country.located)")).fontWeight(.semibold)
                }
                .accessibilityLabel(Text(photo == nil ? "I was \(country.located)" : "Yes, I was \(country.located)"))
            }
            if journey != nil, gap.length > 1 { Button("Another date") { withAnimation(.snappy) { isMoving = true } } }
            Button("Another country") { choosing = true }
            Button("Count nowhere") { answer(all { _ in [] }) }
        }
        .buttonStyle(.bordered)
        .foregroundStyle(Palette.ink)
    }
    private var others: [CountryCode] { journey == nil ? candidates.filter { !(records.first?.countries ?? []).contains($0) } : candidates }
    private func title(_ country: CountryCode) -> String {
        if photo != nil { return String(localized: "No, I was \(country.located)") }
        guard let journey else { return "\(country.flag) \(country.localizedName)" }
        return "\(journey.from.flag) \(journey.to.flag) " + String(localized: "Journey on \(journey.day.formatted())")
    }

    private func mover(_ day: Day) -> some View {
        let set = { (new: Day) in withAnimation(.snappy) { moved = min(max(new, gap.lowerBound), gap.upperBound) } }
        return VStack(alignment: .leading, spacing: 12) {
            Stepper { VStack(alignment: .leading, spacing: 2) {
                Text("Journey on \(day.formatted())").font(.callout.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.ink).contentTransition(.numericText())
                Text("That day counts in both countries.").font(.subheadline).foregroundStyle(Palette.secondary)
            } } onIncrement: { set(day.advanced(by: 1)) } onDecrement: { set(day.advanced(by: -1)) }
            // One day at a time is slow in a long gap.
            if gap.length > 10 {
                Slider(value: Binding(get: { Double(gap.lowerBound.distance(to: day)) }, set: { moved = gap.lowerBound.advanced(by: Int($0.rounded())) }), in: 0...Double(gap.length - 1), step: 1) {
                    Text("Day of the journey")
                }
                .tint(Palette.control)
                .accessibilityValue(Text(day.formatted()))
            }
        }
        .sensoryFeedback(.selection, trigger: day)
    }
}
