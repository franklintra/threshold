import SwiftUI
import ThresholdKit

struct WelcomeStep: View {
    let next: () -> Void

    var body: some View {
        OnboardingPage(title: "Your days in each country, counted",
                       text: "Threshold counts from your location and your photos. It shows what it knows and what it does not, and you have the last word.",
                       primary: .init(title: "Get started", run: next)) {
            VStack(alignment: .leading, spacing: 12) {
                FillingMosaic(ledger: SampleData.ledger, colors: SampleData.colors, today: SampleData.today)
                Text("A made-up year: one square per day, one colour per country.").font(.footnote).foregroundStyle(Palette.secondary)
            }
            OnboardingHint(symbol: "lock", text: "Free and open source. No account, and nothing leaves this device.").font(.subheadline)
        }
    }
}

/// The year of `today`, filled square by square.
private struct FillingMosaic: View {
    let ledger: Ledger
    let colors: [String: Int]
    let today: Day
    private let duration = 2.2
    @State private var start = Date()
    @State private var isFull = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let still = isFull || reduceMotion, days = ledger.records.count
        TimelineView(.animation(minimumInterval: 1 / 40, paused: still)) { timeline in
            let progress = min(1, max(0, timeline.date.timeIntervalSince(start) / duration))
            // Slower at the end, so that the eye arrives on today.
            let shown = still ? days : Int(Double(days) * (1 - pow(1 - progress, 2)))
            Mosaic(ledger: Ledger(records: Array(ledger.records.prefix(shown))), range: Day.startOfYear(today.year)...Day.endOfYear(today.year),
                   colors: colors, columns: 21, spacing: 4, today: shown == days ? today : nil)
        }
        .onAppear { start = Date() }
        .task {
            try? await Task.sleep(for: .seconds(duration))
            isFull = true
        }
    }
}

#Preview { OnboardingView().environment(AppModel()) }
