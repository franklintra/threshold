import SwiftUI
import ThresholdKit

/// The list under the map: the countries of the period, most days first. It says everything the map shows.
struct CountryPanel: View {
    struct Row: Identifiable, Hashable {
        var country: CountryCode
        var tally: Tally
        var id: CountryCode { country }
    }
    var rows: [Row]
    var colors: [String: Int]
    var selection: CountryCode?
    /// nil goes back to all the countries.
    var select: (CountryCode?) -> Void

    private var visited: Int { rows.count { $0.tally.days > 0 && $0.country != .internationalWaters } }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                Section {
                    if let selection, !rows.contains(where: { $0.country == selection }) {
                        row(Row(country: selection, tally: Tally()))
                    }
                    ForEach(rows) { row($0) }
                    if rows.isEmpty && selection == nil {
                        Text("No day is counted in this period yet.")
                            .foregroundStyle(Palette.secondary)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }
                .listSectionSeparator(.hidden, edges: .top)
                // Its licence asks for the name of the source.
                Link("Borders: geoBoundaries, CC BY 4.0, simplified", destination: URL(string: "https://www.geoboundaries.org")!)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondary)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 10, leading: 20, bottom: 10, trailing: 20))
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 44)
            .onChange(of: selection) { if let selection { withAnimation { proxy.scrollTo(selection) } } }
        }
        .safeAreaInset(edge: .top, spacing: 0) { header }
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) { title; Spacer(minLength: 12); reset }
            VStack(alignment: .leading, spacing: 0) { title; reset }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.horizontal, 20)
        .background(Palette.surface)
    }

    private var title: some View {
        Text("\(visited) countries")
            .font(.title3.weight(.semibold))
            .foregroundStyle(Palette.ink)
            .accessibilityAddTraits(.isHeader)
    }
    @ViewBuilder private var reset: some View {
        if selection != nil {
            Button("Show all countries") { select(nil) }
                .font(.subheadline)
                .foregroundStyle(Palette.ink)
                .frame(minHeight: 44)
        }
    }

    private func row(_ row: Row) -> some View {
        let isSelected = row.country == selection, label = CountryRow(row: row, color: Palette.country(row.country, in: colors))
        return Group {
            if row.country == .internationalWaters {
                label.accessibilityElement(children: .combine) // the sea has no outline to show
            } else {
                Button { select(isSelected ? nil : row.country) } label: { label }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .listRowBackground(isSelected ? Palette.empty : Color.clear)
        .listRowSeparatorTint(Palette.line)
        .listRowInsets(EdgeInsets(top: 10, leading: 20, bottom: 10, trailing: 20))
        .id(row.country)
    }
}

private struct CountryRow: View {
    var row: CountryPanel.Row
    var color: Color
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .body) private var square = 14

    var body: some View {
        let isLarge = textSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                swatch
                Text(verbatim: row.country.flag).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: row.country.localizedName).foregroundStyle(Palette.ink)
                    if !isLarge { details }
                }
            }
            if !isLarge { Spacer(minLength: 0) }
            Text("\(row.tally.days) days")
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(row.tally.days > 0 ? Palette.ink : Palette.secondary)
            if isLarge { details }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    @ViewBuilder private var swatch: some View {
        let shape = RoundedRectangle(cornerRadius: square * 0.24)
        Group {
            if row.tally.days > 0 { shape.fill(color) } else { shape.strokeBorder(row.tally.possible > 0 ? color : Palette.secondary, lineWidth: 1.2) }
        }
        .frame(width: square, height: square)
        .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
        .accessibilityHidden(true)
    }

    /// Side by side when they fit, else one under the other.
    @ViewBuilder private var details: some View {
        if row.tally.inferred + row.tally.unchecked + row.tally.possible > 0 {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { parts }
                VStack(alignment: .leading, spacing: 2) { parts }
            }
            .font(.footnote)
            .foregroundStyle(Palette.secondary)
        }
    }
    @ViewBuilder private var parts: some View {
        if row.tally.inferred > 0 { Text("\(row.tally.inferred) inferred") }
        if row.tally.unchecked > 0 { Text("\(row.tally.unchecked) to check") }
        if row.tally.possible > 0 { Text("up to \(row.tally.possible) more") }
    }
}
