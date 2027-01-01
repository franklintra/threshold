import SwiftUI

/// The years in a row, the present one at the end. It follows the pages under it, and a tap goes straight to a year.
struct YearStrip: View {
    /// The oldest first.
    var years: [Int]
    var year: Int
    var choose: (Int) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(years, id: \.self) { item in
                        Button { choose(item) } label: {
                            Text(verbatim: String(item))
                                .font(.callout.weight(item == year ? .bold : .medium))
                                .monospacedDigit()
                                .foregroundStyle(item == year ? Palette.ink : Palette.secondary)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 44)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(item == year ? .isSelected : [])
                        .id(item)
                    }
                }
                .padding(.horizontal, 14)
            }
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(.trailing)
            .onChange(of: year) { withAnimation(.snappy) { proxy.scrollTo(year, anchor: .center) } }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        .background(Palette.ground)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Year"))
    }
}
