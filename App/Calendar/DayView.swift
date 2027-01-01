import SwiftUI
import ThresholdKit

/// A day: where it was, how it is known, its proofs, and the user's own word on it.
struct DayView: View {
    var day: Day
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Days from `day` to the one on screen.
    @State private var shift = 0
    @State private var forward = true
    @State private var detent = PresentationDetent.medium
    @State private var picking: Slot?
    @State private var note = ""
    /// Changes made here, for the haptic.
    @State private var edits = 0
    @FocusState private var isWriting: Bool

    /// The place in the day that the picker fills.
    private enum Slot: Hashable, Identifiable { case replace(Int), add; var id: Self { self } }

    private var current: Day { min(day.advanced(by: shift), max(day, model.today)) }
    private var record: DayRecord { model.ledger[current] }
    private var isPast: Bool { current <= model.today }

    var body: some View {
        NavigationStack {
            ZStack {
                page.id(current).transition(reduceMotion ? .opacity : .push(from: forward ? .trailing : .leading))
            }
            .background(Palette.ground.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Day before", systemImage: "chevron.backward") { move(-1) }
                    Button("Day after", systemImage: "chevron.forward") { move(1) }.disabled(current >= model.today)
                }
            }
            .navigationDestination(item: $picking) { slot in
                CountryPicker(selection: Binding(get: { chosen(slot) }, set: { set($0, in: slot) }), limit: 1)
                    .navigationTitle("Choose a country")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .tint(Palette.ink)
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .sensoryFeedback(.selection, trigger: current)
        .sensoryFeedback(.success, trigger: edits)
        .onAppear { note = model.override(on: current)?.note ?? "" }
        .onChange(of: isWriting) { if isWriting { detent = .large } else { saveNote() } }
        .onDisappear(perform: saveNote)
    }

    private var page: some View {
        List {
            header
            if isPast {
                countries
                proofs
                noteSection
            }
        }
        .listSectionSpacing(.compact)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 0, for: .scrollContent)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollDismissesKeyboard(.interactively)
        .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { drag in
            let across = drag.translation.width
            if abs(across) > 2 * abs(drag.translation.height), abs(across) > 70 { move(across < 0 ? 1 : -1) }
        })
    }

    // MARK: Parts

    private var header: some View {
        Section {
            HStack(alignment: .top, spacing: 16) {
                Mosaic(ledger: model.ledger, range: current...current, colors: model.colors, columns: 1).frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(current.formatted(Date.FormatStyle(capitalizationContext: .beginningOfSentence).weekday(.wide).day().month(.wide).year()))
                        .font(.subheadline).foregroundStyle(Palette.secondary)
                    Text(record.whereabouts(today: model.today)).font(.title2.bold()).foregroundStyle(Palette.ink)
                    Text(model.reason(for: current)).font(.subheadline).foregroundStyle(Palette.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 8, trailing: 4))
        }
    }

    private var countries: some View {
        let isLarge = typeSize.isAccessibilitySize
        let words = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 12))
        return Section {
            Group {
                ForEach(Array(record.countries.enumerated()), id: \.offset) { i, country in
                    HStack(spacing: 12) {
                        Button { pick(.replace(i)) } label: {
                            HStack(spacing: 12) {
                                flag(country)
                                words {
                                    Text(country.localizedName)
                                    if !isLarge { Spacer(minLength: 8) }
                                    if record.countries.count > 1 {
                                        if i == 0 { Text("First").foregroundStyle(Palette.secondary) }
                                        if i == record.countries.count - 1 { Text("At midnight").foregroundStyle(Palette.secondary) }
                                    }
                                }
                                .multilineTextAlignment(.leading) // A borderless button centres its text.
                                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                                if isLarge { Spacer(minLength: 0) }
                                if record.countries.count == 1 {
                                    Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondary).accessibilityHidden(true)
                                }
                            }
                            .contentShape(.rect)
                        }
                        .accessibilityHint(Text("Changes the country"))
                        // A swipe on the row would also go to the next day, so the button is in sight.
                        if record.countries.count > 1 {
                            Button { var left = record.countries; left.remove(at: i); set(left) } label: {
                                Image(systemName: "minus.circle").foregroundStyle(Palette.secondary).frame(width: 36, height: 36).contentShape(.rect)
                            }
                            .accessibilityLabel(Text("Remove \(country.localizedName)"))
                        }
                    }
                    .buttonStyle(.borderless)
                }
                if record.isToCheck, record.counts { action("Confirm", symbol: "checkmark") { set(record.countries) } }
                ForEach(record.alternatives, id: \.self) { country in
                    Button { set(model.countries(on: current, trusting: country)) } label: {
                        HStack(spacing: 12) { flag(country); Text("I was \(country.located)").alignmentGuide(.listRowSeparatorLeading) { $0[.leading] } }
                    }
                }
                if record.countries.isEmpty {
                    if record.candidates.count == 2 {
                        Button { set(record.candidates) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "arrow.left.arrow.right").frame(minWidth: 28).foregroundStyle(Palette.secondary).accessibilityHidden(true)
                                Text("\(record.candidates[0].localizedName), then \(record.candidates[1].localizedName)")
                            }
                        }
                    }
                    action(record.candidates.isEmpty ? "Choose the country" : "Another country", symbol: "magnifyingglass") { pick(.replace(0)) }
                } else {
                    if record.countries.count == 1 { action("Add a second country", symbol: "plus") { pick(.add) } }
                    if record.countries.count == 2 { action("Swap the order", symbol: "arrow.up.arrow.down") { set(record.countries.reversed()) } }
                }
                if !(record.status == .manual && record.countries.isEmpty) { action("Count nowhere", symbol: "nosign") { set([]) } }
                if model.override(on: current) != nil {
                    action("Go back to what the phone saw", symbol: "arrow.uturn.backward") {
                        withAnimation(.snappy) { model.clearOverrides(current...current) }
                        note = ""
                    }
                }
            }
            .foregroundStyle(Palette.ink)
        } header: { Text(record.isToCheck && record.counts ? "To check" : "Where you were").foregroundStyle(Palette.secondary) }
        .listRowBackground(Palette.surface)
    }
    private func flag(_ country: CountryCode) -> some View { Text(country.flag).font(.title3).frame(minWidth: 28).accessibilityHidden(true) }
    private func action(_ title: LocalizedStringKey, symbol: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: 12) {
                Image(systemName: symbol).frame(minWidth: 28).foregroundStyle(Palette.secondary).accessibilityHidden(true)
                Text(title)
            }
        }
    }

    private var proofs: some View {
        let sightings = model.sightings(on: current)
        return Section {
            if sightings.isEmpty {
                Text("Nothing on this day").foregroundStyle(Palette.secondary)
            } else {
                ForEach(sightings) { ProofRow(sighting: $0) }
            }
        } header: { Text("What the phone saw").foregroundStyle(Palette.secondary) }
        .listRowBackground(Palette.surface)
    }

    /// A note lives with the user's own word on a day, so it needs a day whose countries are known.
    @ViewBuilder private var noteSection: some View {
        if record.status == .manual || record.counts {
            Section {
                TextField("A flight, a border, a reason", text: $note, axis: .vertical).focused($isWriting).lineLimit(1...6)
            } header: {
                Text("Note").foregroundStyle(Palette.secondary)
            } footer: {
                if record.status != .manual { Text("With a note, the countries of this day stay as they are now.").foregroundStyle(Palette.secondary) }
            }
            .listRowBackground(Palette.surface)
        }
    }

    // MARK: Changes

    private func move(_ step: Int) {
        guard current.advanced(by: step) <= max(day, model.today) else { return }
        saveNote()
        isWriting = false
        forward = step > 0
        // The transition reads `forward` when the animation starts: one turn later it is up to date.
        Task {
            withAnimation(.snappy(duration: 0.28)) { shift += step }
            note = model.override(on: current)?.note ?? ""
        }
    }
    private func pick(_ slot: Slot) { saveNote(); detent = .large; picking = slot }
    private func chosen(_ slot: Slot) -> [CountryCode] {
        if case .replace(let i) = slot, record.countries.indices.contains(i) { return [record.countries[i]] }
        return []
    }
    private func set(_ choice: [CountryCode], in slot: Slot) {
        guard let country = choice.last else { return }
        var countries = record.countries
        if case .replace(let i) = slot, countries.indices.contains(i) { countries[i] = country } else { countries.append(country) }
        // The same country twice in a row is one country.
        set(countries.enumerated().filter { $0.offset == 0 || countries[$0.offset - 1] != $0.element }.map(\.element))
        picking = nil
    }
    private func set(_ countries: [CountryCode]) {
        withAnimation(.snappy) { model.setDays(current...current, to: countries) }
        edits += 1
    }
    private func saveNote() {
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines), old = model.override(on: current)
        guard text != (old?.note ?? ""), old != nil || record.counts else { return }
        model.setDays(current...current, to: old?.countries ?? record.countries, note: text)
    }
}
