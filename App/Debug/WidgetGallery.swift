#if DEBUG
import SwiftUI
import ThresholdKit
import WidgetKit

/// Every widget at its real size, for the pictures: nobody can place a widget on a Home Screen from a script. Made for an iPad, which is wide
/// enough. Pages: "" (iPhone 14 Pro sizes), "large" (the largest iPhones), "tinted" (the modes without colours), "states" (the other contents).
struct WidgetGallery: View {
    var page: String

    /// Apple's tables for 393 by 852 points and for 430 by 932.
    private struct Sizes {
        var small, medium, large, circular, rectangular, inline: CGSize
        static let pro = Sizes(small: .init(width: 158, height: 158), medium: .init(width: 338, height: 158), large: .init(width: 338, height: 354),
                               circular: .init(width: 72, height: 72), rectangular: .init(width: 160, height: 72), inline: .init(width: 234, height: 26))
        static let max = Sizes(small: .init(width: 170, height: 170), medium: .init(width: 364, height: 170), large: .init(width: 364, height: 382),
                               circular: .init(width: 76, height: 76), rectangular: .init(width: 172, height: 76), inline: .init(width: 257, height: 26))
        func size(_ family: WidgetFamily) -> CGSize {
            switch family {
            case .systemSmall: small
            case .systemMedium: medium
            case .accessoryCircular: circular
            case .accessoryRectangular: rectangular
            case .accessoryInline: inline
            default: large
            }
        }
    }
    private typealias Limits = OverviewEntry<LimitConfiguration>
    private typealias Year = OverviewEntry<YearConfiguration>
    private typealias Presence = OverviewEntry<Bool>

    private var sizes: Sizes { page == "large" ? .max : .pro }
    private var isTinted: Bool { page == "tinted" }

    var body: some View {
        VStack(spacing: 22) { if page == "states" { states } else { all } }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if isTinted { LinearGradient(colors: [Color(light: 0x6E8299, dark: 0x3B4A5C), Color(light: 0x3C4C60, dark: 0x171D26)], startPoint: .top, endPoint: .bottom) }
                else { Color(light: 0xCDD3DA, dark: 0x2C323B) }
            }
            .ignoresSafeArea()
            .statusBarHidden()
    }

    @ViewBuilder private var all: some View {
        // As on a Home Screen, where a large widget is as tall as two rows. The first block is docs/screens/widgets.png.
        HStack(spacing: 22) {
            widget(.systemLarge) { YearWidgetView(entry: .sample) }
            VStack(spacing: 0) {
                HStack(spacing: 22) {
                    widget(.systemSmall) { LimitWidgetView(entry: .sample) }
                    widget(.systemSmall) { PresenceWidgetView(entry: .sample) }
                }
                Spacer(minLength: 0)
                widget(.systemMedium) { LimitWidgetView(entry: .sample) }
            }
        }
        .frame(height: sizes.large.height)
        HStack(spacing: 22) {
            widget(.systemLarge) { LimitWidgetView(entry: .sample) }
            VStack(spacing: 0) {
                HStack(spacing: 22) {
                    widget(.systemSmall) { YearWidgetView(entry: .sample) }
                    widget(.systemSmall) { LimitWidgetView(entry: Limits.over) }
                }
                Spacer(minLength: 0)
                widget(.systemMedium) { YearWidgetView(entry: .sample) }
            }
        }
        .frame(height: sizes.large.height)
        lockScreen
    }
    /// What the samples do not show: one limit, a limit over, long names, nothing yet.
    @ViewBuilder private var states: some View {
        HStack(spacing: 22) {
            widget(.systemSmall) { LimitWidgetView(entry: .empty) }
            widget(.systemSmall) { LimitWidgetView(entry: .noLimit) }
            widget(.systemSmall) { PresenceWidgetView(entry: Presence.atSea) }
            widget(.systemSmall) { PresenceWidgetView(entry: Presence.unknown) }
            widget(.systemSmall) { LimitWidgetView(entry: Limits.long) }
        }
        HStack(spacing: 22) {
            widget(.systemMedium) { LimitWidgetView(entry: .oneLimit) }
            widget(.systemMedium) { LimitWidgetView(entry: Limits.long) }
        }
        HStack(spacing: 22) {
            widget(.systemLarge) { LimitWidgetView(entry: Limits.over) }
            widget(.systemLarge) { LimitWidgetView(entry: Limits.long) }
        }
        HStack(spacing: 22) {
            lock(.accessoryCircular) { LimitWidgetView(entry: Limits.long) }
            lock(.accessoryCircular) { LimitWidgetView(entry: Limits.over) }
            lock(.accessoryCircular) { LimitWidgetView(entry: .empty) }
            lock(.accessoryRectangular) { LimitWidgetView(entry: Limits.long) }
            lock(.accessoryRectangular) { LimitWidgetView(entry: .empty) }
        }
        .padding(18).background(Color(light: 0x46566A, dark: 0x1B222C), in: .rect(cornerRadius: 28))
    }
    private var lockScreen: some View {
        VStack(spacing: 14) {
            HStack(spacing: 22) {
                lock(.accessoryInline) { LimitWidgetView(entry: .sample) }
                lock(.accessoryInline) { PresenceWidgetView(entry: .sample) }
            }
            HStack(spacing: 22) {
                lock(.accessoryCircular) { LimitWidgetView(entry: .sample) }
                lock(.accessoryCircular) { PresenceWidgetView(entry: .sample) }
                lock(.accessoryRectangular) { LimitWidgetView(entry: .sample) }
                lock(.accessoryRectangular) { PresenceWidgetView(entry: .sample) }
            }
        }
        .padding(18).background(Color(light: 0x46566A, dark: 0x1B222C), in: .rect(cornerRadius: 28))
    }

    /// A Home Screen widget. Tinted, the system drops the ground and keeps only the opacity of each colour.
    @ViewBuilder private func widget(_ family: WidgetFamily, @ViewBuilder content: () -> some View) -> some View {
        let size = sizes.size(family), shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let view = content().environment(\.drawnFamily, family).padding(16).frame(width: size.width, height: size.height)
        if isTinted {
            view.environment(\.widgetRenderingMode, .accented).background(.white.opacity(0.14), in: shape).clipShape(shape).environment(\.colorScheme, .dark)
        } else {
            view.background(Palette.ground, in: shape).clipShape(shape)
        }
    }
    private func lock(_ family: WidgetFamily, @ViewBuilder content: () -> some View) -> some View {
        let size = sizes.size(family)
        return content().font(.subheadline).lineLimit(family == .accessoryInline ? 1 : nil)
            .environment(\.drawnFamily, family).environment(\.widgetRenderingMode, .vibrant)
            .frame(width: size.width, height: size.height)
            .clipped()
            .tint(.white).environment(\.colorScheme, .dark)
    }
}

extension OverviewEntry where Configuration == LimitConfiguration {
    fileprivate static func with(_ rules: [Rule]) -> Self { var entry = sample; entry.overview?.rules = rules; return entry }
    fileprivate static var over: Self {
        with([Rule(name: "", countries: [CountryCode("FR")], window: .year(startMonth: 1, startDay: 1), limit: 90)])
    }
    /// Names and numbers as long as the catalog has them.
    fileprivate static var long: Self {
        let presets = ["canada-citizenship-1095", "us-substantial-presence", "schengen-90-180", "uae-183"].compactMap { RuleCatalog.preset($0)?.template }
        return with(presets.isEmpty ? SampleData.rules : presets)
    }
}
extension OverviewEntry where Configuration == Bool {
    fileprivate static var atSea: Self { var entry = sample; entry.overview?.country = .internationalWaters; entry.overview?.place = nil; return entry }
    fileprivate static var unknown: Self { var entry = sample; entry.overview?.country = nil; return entry }
}

/// The system's controls with the colours of the app, which are hard to reach in a picture.
struct ControlGallery: View {
    var showsAlert: Bool
    @State private var isOn = true
    @State private var isOff = false
    @State private var text = "Text"
    @State private var number = 12.0
    @State private var day = SampleData.today
    @State private var asks = false
    @FocusState private var isTyping: Bool

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Toggle(isOn: $isOn) { Text(verbatim: "On") }.tint(Palette.control)
                    Toggle(isOn: $isOff) { Text(verbatim: "Off") }.tint(Palette.control)
                    Slider(value: $number, in: 0...20).tint(Palette.control)
                    Stepper(value: $number) { Text(verbatim: "Stepper") }
                    TextField(text: $text) { Text(verbatim: "Name") }.focused($isTyping)
                    Link(destination: URL(string: "https://example.com")!) { Label { Text(verbatim: "Link") } icon: { Image(systemName: "link") } }
                    Button { asks = true } label: { Text(verbatim: "Button") }
                    LimitDayPicker(title: "Last day", day: $day, range: SampleData.today...SampleData.today.adding(months: 12)).datePickerStyle(.graphical)
                }
                .listRowBackground(Palette.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Palette.ground)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button {} label: { Text("Save") } } }
            .alert(Text("Erase all your days and limits?"), isPresented: $asks) {
                Button("Erase everything", role: .destructive) {}
                Button("Cancel", role: .cancel) {}
            } message: { Text("You cannot undo this.") }
        }
        .onAppear { if showsAlert { asks = true } else { isTyping = true } }
    }
}
#endif
