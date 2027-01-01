import SwiftUI
import ThresholdKit

struct LocationStep: View {
    let next: () -> Void
    @State private var isAsking = false
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            // Between the two dialogs the permission is already "while using": the explanation stays until both are answered.
            switch isAsking ? .notAsked : model.locationPermission {
            case .notAsked: explanation
            case .always, .granted: done
            case .whenInUse, .limited:
                missing(title: "Threshold only sees you when you open it",
                        text: "A day on which you do not open the app will be missing, unless a photo fills it. With “Always”, Threshold notices a new country by itself.")
            case .denied:
                missing(title: "Threshold cannot see where you are",
                        text: "It can still count from your photos and from the days you enter yourself. New days without a photo will be missing.")
            }
        }
        // iOS gives no answer to the app after "Allow Once" or "Keep Only While Using", so do not wait for one for ever.
        .task(id: phase) {
            guard phase == .active, isAsking else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled, model.locationPermission != .notAsked { isAsking = false }
        }
    }

    private var explanation: some View {
        OnboardingPage(title: "Count your days without opening the app",
                       text: "Your location says which country you are in. Threshold needs it all the time, because nobody opens an app at every border.",
                       primary: .init(title: "Turn on location", isBusy: isAsking, run: ask),
                       secondary: .init(title: "Not now", run: next)) {
            VStack(alignment: .leading, spacing: 16) {
                Text("iOS asks you two questions").font(.headline)
                OnboardingHint(symbol: "1.circle.fill", text: "First, tap “Allow While Using App”.")
                OnboardingHint(symbol: "2.circle.fill", text: "Then, tap “Change to Always Allow”.")
            }
            .onboardingCard()
            OnboardingHint(symbol: "lock", text: "Your position never leaves this device: the borders are inside the app.").font(.subheadline)
        }
    }

    private var done: some View {
        OnboardingPage(title: "Your days now count by themselves",
                       text: "Threshold notices when you change country, even when it is closed. Your position never leaves this device.",
                       primary: .init(title: "Continue", run: next)) {}
    }

    private func missing(title: LocalizedStringKey, text: LocalizedStringKey) -> some View {
        OnboardingPage(title: title, text: text,
                       primary: .init(title: "Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) },
                       secondary: .init(title: "Continue without it", run: next)) {
            OnboardingHint(symbol: "gear", text: "In Settings, tap “Location”, then “Always”.").onboardingCard()
        }
    }

    private func ask() {
        isAsking = true
        Task {
            await model.requestLocation()
            isAsking = false
            if model.locationPermission == .always { next() }
        }
    }
}
