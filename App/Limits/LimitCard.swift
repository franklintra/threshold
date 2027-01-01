import SwiftUI
import ThresholdKit

/// A sentence that starts with a number, the number in large type. The sentence stays whole, so each language keeps its own order of words.
struct LimitHeadline: View {
    var sentence: String
    @ScaledMetric private var size: CGFloat

    init(_ sentence: String, size: CGFloat = 46) {
        self.sentence = sentence
        _size = ScaledMetric(wrappedValue: size, relativeTo: .largeTitle)
    }

    private var styled: AttributedString {
        var text = AttributedString(sentence)
        text.font = .title3.weight(.semibold)
        // Digits and the separators between them, up to the first letter.
        guard let first = sentence.firstIndex(where: \.isNumber) else { return text }
        let digits = sentence[first...].prefix { !$0.isLetter }
        guard let last = digits.lastIndex(where: \.isNumber), let range = Range(first..<sentence.index(after: last), in: text) else { return text }
        text[range].font = .system(size: size, weight: .bold).monospacedDigit()
        text[range].tracking = -size * 0.02
        return text
    }

    var body: some View {
        Text(styled)
            .foregroundStyle(Palette.ink)
            .lineLimit(2)
            .minimumScaleFactor(0.5)
            .contentTransition(.numericText())
    }
}

/// Days with a proof in full, inferred ones paler, those to check paler with an outline, as in the mosaic. When the count is over, the bar holds it all and a line marks the limit.
struct LimitBar: View {
    var used: Int
    var inferred = 0
    var unchecked = 0
    var limit: Int
    var color: Color

    var body: some View {
        Canvas { context, size in
            let scale = size.width / CGFloat(max(1, limit, used))
            func rect(_ from: Int, _ to: Int) -> CGRect { CGRect(x: CGFloat(from) * scale, y: 0, width: CGFloat(to - from) * scale, height: size.height) }
            let shape = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height * 0.36)
            var inside = context
            inside.clip(to: shape)
            inside.fill(shape, with: .color(Palette.empty))
            let proven = max(0, used - inferred - unchecked)
            inside.fill(Path(rect(0, proven)), with: .color(color))
            inside.fill(Path(rect(proven, used)), with: .color(color.opacity(0.5)))
            if unchecked > 0 {
                // A few days make a narrow box: with round corners it would read as a zero.
                let box = rect(used - unchecked, used).insetBy(dx: 1, dy: 1), outline = Path(roundedRect: box, cornerRadius: min(size.height * 0.28, box.width * 0.2))
                inside.stroke(outline, with: .color(color), lineWidth: 2)
            }
            if used > limit {
                // Ground on both sides keeps the line visible on ink.
                let x = CGFloat(limit) * scale
                inside.fill(Path(CGRect(x: x - 3, y: 0, width: 6, height: size.height)), with: .color(Palette.surface))
                inside.fill(Path(CGRect(x: x - 1, y: 0, width: 2, height: size.height)), with: .color(Palette.ink))
            }
        }
        .frame(height: 16)
        .accessibilityHidden(true)
    }
}

/// One limit: its name, the days left, the bar, the count and what comes next.
struct LimitCard: View {
    var rule: Rule
    var evaluation: RuleEvaluation
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let outlook = RuleOutlook(rule, evaluation, in: model)
        // With the days to check, the count is too long to stand beside a sentence.
        let isStacked = typeSize.isAccessibilitySize || evaluation.unchecked > 0
        let layout = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if !rule.countries.isEmpty { Text(rule.flags).accessibilityHidden(true) }
                Text(rule.displayName).font(.headline).foregroundStyle(Palette.ink).lineLimit(3)
                Spacer(minLength: 4)
                if rule.isPinned {
                    Image(systemName: "pin.fill").font(.footnote).foregroundStyle(Palette.secondary).accessibilityLabel(Text("Shown first on Home"))
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                LimitHeadline(outlook.headline)
                Spacer(minLength: 0)
                if outlook.isOver { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.ink).accessibilityHidden(true) }
                if outlook.isReached { Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.ink).accessibilityHidden(true) }
            }
            LimitBar(used: evaluation.used, inferred: outlook.inferred, unchecked: evaluation.unchecked, limit: evaluation.limit, color: rule.color(in: model))
            layout {
                if let next = outlook.next { Text(next).foregroundStyle(Palette.ink) }
                if !isStacked { Spacer(minLength: 0) }
                Text(outlook.count).monospacedDigit().foregroundStyle(Palette.secondary).layoutPriority(1)
            }
            .font(.subheadline)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}
