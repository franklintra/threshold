import SwiftUI
import ThresholdKit

/// The first minutes with the app: what it does, location, photos, limits. Every permission can be skipped, and every step can be left backwards.
struct OnboardingView: View {
    enum Step: String, CaseIterable { case welcome, location, photos, limits }
    private static let steps = Step.allCases.filter { $0 != .limits || Features.limits }

    /// Kept on disk because iOS ends the app when its photo access changes in Settings; the user then comes back to the same step.
    @AppStorage("onboardingStep") private var saved = Step.welcome
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var step: Step {
        #if DEBUG
        // Pictures of one step: THRESHOLD_STEP=location, with or without THRESHOLD_DEMO=onboarding.
        if let name = ProcessInfo.processInfo.environment["THRESHOLD_STEP"], let step = Step(rawValue: name) { return step }
        #endif
        return saved
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                switch step {
                case .welcome: WelcomeStep { advance(from: .welcome) }
                case .location: LocationStep { advance(from: .location) }
                case .photos: PhotosStep { advance(from: .photos) }
                case .limits: LimitsStep(finish: finish)
                }
            }
            .id(step)
            .transition(.opacity)
        }
        .background(Palette.ground.ignoresSafeArea())
        .foregroundStyle(Palette.ink)
        .onChange(of: step) { AccessibilityNotification.ScreenChanged().post() }
    }

    private var header: some View {
        let steps = Self.steps, index = steps.firstIndex(of: step) ?? 0
        return ZStack {
            HStack(spacing: 5) {
                ForEach(0..<steps.count, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 3).fill(i <= index ? Palette.ink : Palette.line).frame(width: 11, height: 11)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(Text("Step \(index + 1) of \(steps.count)"))
            HStack {
                if index > 0 {
                    Button { move(to: steps[index - 1]) } label: {
                        Image(systemName: "chevron.backward").font(.body.weight(.semibold)).frame(width: 28, height: 30)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel(Text("Back"))
                }
                Spacer()
            }
        }
        // The symbol of a navigation bar does not grow either; the steps need the room.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 16)
        .frame(height: 52)
    }

    /// A permission dialog can answer after the user left its step, so a step only moves on from itself.
    private func advance(from origin: Step) {
        guard step == origin, let i = Self.steps.firstIndex(of: origin) else { return }
        if i + 1 < Self.steps.count { move(to: Self.steps[i + 1]) } else { finish() }
    }
    private func finish() {
        saved = .welcome
        model.finishOnboarding()
    }
    private func move(to next: Step) { withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { saved = next } }
}

/// The frame of a step: a title, a few words, the content, and the buttons that stay at the bottom.
struct OnboardingPage<Content: View>: View {
    struct Action {
        var title: LocalizedStringKey
        var isBusy = false
        var run: () -> Void
    }
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    let primary: Action
    var secondary: Action?
    @ViewBuilder let content: Content

    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    Text(text).font(.body).foregroundStyle(Palette.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                content
                // At the largest sizes two pinned buttons would cover half the screen.
                if typeSize.isAccessibilitySize { secondaryButton }
            }
            .frame(maxWidth: 480, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(width == .regular ? .center : .top, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .safeAreaBar(edge: .bottom) {
            VStack(spacing: 4) {
                Button(action: primary.run) {
                    HStack(spacing: 10) {
                        if primary.isBusy { ProgressView().tint(Palette.ground) }
                        Text(primary.title).font(.headline).multilineTextAlignment(.center)
                    }
                    .foregroundStyle(Palette.ground)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .tint(Palette.ink)
                .allowsHitTesting(!primary.isBusy)
                if !typeSize.isAccessibilitySize { secondaryButton }
            }
            .frame(maxWidth: 480)
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder private var secondaryButton: some View {
        if let secondary {
            Button(action: secondary.run) {
                Text(secondary.title).multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.secondary)
        }
    }
}

/// A symbol and a sentence. The symbol keeps to the first line.
struct OnboardingHint: View {
    let symbol: String
    let text: LocalizedStringKey
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).font(.title3).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension View {
    func onboardingCard() -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Palette.surface, in: .rect(cornerRadius: 18))
    }
}
