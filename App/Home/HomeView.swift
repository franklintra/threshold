import SwiftUI
import ThresholdKit

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    /// The page on the screen. nil: the present year, also after New Year's Eve.
    @State private var shown: Int? = Demo.screen == "past" ? Int(Demo.argument) : nil

    /// The oldest first, so that the past is on the left.
    private var years: [Int] { model.years.reversed() }
    private var year: Int { shown ?? model.today.year }

    var body: some View {
        NavigationStack {
            Group {
                if model.ledger.first == nil { EmptyHome() } else { pages }
            }
            .background(Palette.ground.ignoresSafeArea())
            .navigationTitle("Home")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(removing: .title)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Export", systemImage: "square.and.arrow.up") { router.sheet = .export }.disabled(model.ledger.first == nil)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { router.sheet = .settings }
                }
            }
        }
        .tint(Palette.ink)
    }

    /// One page per year: a swipe to the right goes back in time.
    private var pages: some View {
        GeometryReader { screen in
            let bars = screen.safeAreaInsets
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(years, id: \.self) { year in
                        YearPage(year: year).safeAreaPadding(.top, bars.top).safeAreaPadding(.bottom, bars.bottom).containerRelativeFrame(.horizontal)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $shown)
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(.trailing)
            // Each page scrolls under the bars by itself.
            .ignoresSafeArea(.container, edges: .vertical)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if years.count > 1 { YearStrip(years: years, year: year) { new in withAnimation(.snappy) { shown = new } } }
        }
        .sensoryFeedback(.selection, trigger: year)
    }
}

private struct YearPage: View {
    var year: Int
    @State private var highlighted: CountryCode?
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    private var range: ClosedRange<Day> { Day.startOfYear(year)...Day.endOfYear(year) }
    private var isPresent: Bool { year == model.today.year }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                headline.padding(.bottom, 28)
                YearMosaic(year: year, highlighted: highlighted, unfolds: isPresent).zIndex(1)
                YearLegend(range: range, highlighted: $highlighted).padding(.top, 14)
                MarkLegend(model.ledger.records(in: range)).padding(.top, 8)
                HomeRows(range: range, isPresent: isPresent).padding(.top, 18)
            }
            .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 32)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private var headline: some View {
        if let headline = Headline.make(model, year: year) {
            if let rule = headline.rule {
                Button { router.sheet = .rule(rule) } label: { HeadlineView(headline: headline).contentShape(.rect) }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("Opens the limit"))
            } else {
                HeadlineView(headline: headline)
            }
        }
        if Features.limits, model.statuses.isEmpty, isPresent {
            Button { router.sheet = .ruleCatalog } label: { Label("Add a limit", systemImage: "plus").fontWeight(.semibold) }
                .buttonStyle(.glass)
                .controlSize(.large)
                .padding(.top, 16)
        }
    }
}

/// What needs the user, then the other limits, as plain rows.
private struct HomeRows: View {
    var range: ClosedRange<Day>
    var isPresent: Bool
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    private var open: Int { model.ledger.records(in: range).count(where: \.isToCheck) }
    /// Next to a day that counts nowhere, a day can be without a guess.
    private var isGuessed: Bool { model.ledger.records(in: range).contains { $0.isToCheck && $0.counts } }

    var body: some View {
        VStack(spacing: 0) {
            if open > 0 {
                HomeRow(title: Text("\(open) days to check"), detail: isGuessed ? Text("They count for the most likely country.") : nil) { router.sheet = .review }
            }
            if isPresent {
                ServiceRows()
                ForEach(model.statuses.filter { $0.id != model.headline?.id }) { status in
                    HomeRow(title: Text(title(status.rule)), value: Text(value(status))) { router.sheet = .rule(status.id) }
                }
            }
        }
        // The last line closes the list, as each row draws the one above it.
        .overlay(alignment: .bottom) { Palette.line.frame(height: 1) }
        .animation(.snappy, value: open)
    }

    private func title(_ rule: Rule) -> String {
        guard rule.name.isEmpty, rule.presetID == nil || rule.presetID == "generic-183" else { return rule.displayName }
        return String(localized: "\(rule.countries.map(\.localizedName).formatted(.list(type: .and, width: .narrow))), \(rule.limit) days")
    }
    private func value(_ status: AppModel.RuleStatus) -> String {
        let e = status.evaluation
        if status.rule.goal == .reach { return e.used >= e.limit ? String(localized: "Goal reached") : String(localized: "\(e.remaining) to go") }
        return e.state == .exceeded ? String(localized: "\(e.used - e.limit) over") : String(localized: "\(e.remaining) left")
    }
}

/// The location, the photos: one calm row for each thing that stops the count.
private struct ServiceRows: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.openURL) private var openURL

    var body: some View {
        switch model.locationPermission {
        case .notAsked:
            HomeRow(title: Text("Count new days by location"), value: Text("Turn on")) { Task { await model.requestLocation() } }
        case .denied:
            HomeRow(title: Text("Location is off, so new days are not seen"), value: Text("Settings")) { openSettings() }
        case .whenInUse:
            HomeRow(title: Text("Days count only while the app is open"), value: Text("Allow always")) { openSettings() }
        case .always, .limited, .granted: EmptyView()
        }
        if model.photoPermission == .notAsked {
            HomeRow(title: Text("Find past days in your photos"), value: Text("Start")) { Task { await readPhotos(model) } }
        }
        if model.isCloudElsewhere {
            HomeRow(title: Text("iCloud is no longer up to date"), detail: Text("Another device has taken over the copy."), value: Text("Settings")) { router.sheet = .settings }
        } else if model.isCloudFull {
            HomeRow(title: Text("iCloud is no longer up to date"), detail: Text("Your history is too large for iCloud. Export a backup instead."), value: Text("Settings")) { router.sheet = .settings }
        }
        PhotoScanRow()
    }
    private func openSettings() { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
}

@MainActor private func readPhotos(_ model: AppModel) async {
    await model.requestPhotos()
    if model.photoPermission == .granted || model.photoPermission == .limited { await model.scanPhotos() }
}

private struct PhotoScanRow: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        switch model.photoScan {
        case .running(let done, let total):
            VStack(alignment: .leading, spacing: 8) {
                Text("Reading your photos")
                ProgressView(value: Double(min(done, total)), total: Double(max(1, total))).tint(Palette.ink)
            }
            .font(.callout).foregroundStyle(Palette.ink)
            .padding(.vertical, 14)
            .overlay(alignment: .top) { Palette.line.frame(height: 1) }
        case .failed(let message):
            HomeRow(title: Text(message), value: Text("Try again")) { Task { await model.scanPhotos() } }
        case .idle, .finished: EmptyView()
        }
    }
}

private struct HomeRow: View {
    var title: Text
    var detail: Text?
    var value: Text?
    var action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 12))
        Button(action: action) {
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    title.fontWeight(.semibold).monospacedDigit().foregroundStyle(Palette.ink)
                    detail?.font(.subheadline).foregroundStyle(Palette.secondary)
                }
                .multilineTextAlignment(.leading)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                if let value {
                    value.monospacedDigit().foregroundStyle(Palette.secondary).contentTransition(.numericText())
                } else if !typeSize.isAccessibilitySize {
                    Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondary).accessibilityHidden(true)
                }
            }
            .font(.callout)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .overlay(alignment: .top) { Palette.line.frame(height: 1) }
    }
}

/// The first day, before anything is known.
private struct EmptyHome: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @ScaledMetric(relativeTo: .body) private var square: CGFloat = 44

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                RoundedRectangle(cornerRadius: square * 0.24)
                    .fill(Palette.empty)
                    .overlay { RoundedRectangle(cornerRadius: square * 0.32).inset(by: -4).stroke(Palette.ink, lineWidth: 2.5) }
                    .frame(width: square, height: square)
                    .padding(4)
                    .accessibilityHidden(true)
                Text("Your first square").font(.largeTitle.bold()).padding(.top, 24)
                Text("Each day becomes a square in the colour of its country. Today’s comes with your location, and the past ones can come from the photos you already have.")
                    .font(.body).foregroundStyle(Palette.secondary).padding(.top, 8).padding(.bottom, 28)
                VStack(spacing: 0) {
                    ServiceRows()
                    HomeRow(title: Text("Fill in the days yourself"), value: nil) { router.tab = .calendar }
                }
                .overlay(alignment: .bottom) { Palette.line.frame(height: 1) }
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 24).padding(.vertical, 32)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
    }
}
