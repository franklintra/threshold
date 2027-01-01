import SwiftUI
import ThresholdKit

/// What Threshold may see and do, with a way to repair each one.
struct AccessSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            location
            photos
            if Features.limits { notifications }
        } header: { Text("Access").foregroundStyle(Palette.secondary) }
    }

    @ViewBuilder private var location: some View {
        switch model.locationPermission {
        case .always, .granted: AccessRow(title: "Location", symbol: "location", status: "Always")
        case .whenInUse, .limited:
            AccessRow(title: "Location", symbol: "location", status: "While using the app",
                      problem: "Days on which you do not open the app can be missing. In Settings, tap “Location”, then “Always”.",
                      fix: "Open Settings", run: openSettings)
        case .denied:
            AccessRow(title: "Location", symbol: "location.slash", status: "Not allowed",
                      problem: "New days are missing unless a photo fills them. In Settings, tap “Location”, then “Always”.",
                      fix: "Open Settings", run: openSettings)
        case .notAsked:
            AccessRow(title: "Location", symbol: "location.slash", status: "Not allowed", problem: "New days are missing unless a photo fills them.",
                      fix: "Turn on location") { Task { await model.requestLocation() } }
        }
    }

    @ViewBuilder private var photos: some View {
        switch model.photoPermission {
        case .granted, .always, .whenInUse: AccessRow(title: "Photos", symbol: "photo", status: "All photos")
        case .limited:
            AccessRow(title: "Photos", symbol: "photo", status: "Some photos", problem: "The trips outside the photos you chose are missing.",
                      fix: "Open Settings", run: openSettings)
        case .denied:
            AccessRow(title: "Photos", symbol: "photo", status: "Not allowed", problem: "Threshold cannot find your past days.",
                      fix: "Open Settings", run: openSettings)
        case .notAsked:
            AccessRow(title: "Photos", symbol: "photo", status: "Not allowed", problem: "Threshold cannot find your past days.", fix: "Read my photos") {
                Task {
                    await model.requestPhotos()
                    if [.granted, .limited].contains(model.photoPermission) { await model.scanPhotos(full: true) }
                }
            }
        }
    }

    @ViewBuilder private var notifications: some View {
        switch model.notificationPermission {
        case .granted, .always, .whenInUse, .limited: AccessRow(title: "Notifications", symbol: "bell", status: "Allowed")
        case .denied:
            AccessRow(title: "Notifications", symbol: "bell.slash", status: "Not allowed", problem: "Threshold cannot warn you before a limit.", fix: "Open Settings") {
                openURL(URL(string: UIApplication.openNotificationSettingsURLString)!)
            }
        case .notAsked:
            AccessRow(title: "Notifications", symbol: "bell.slash", status: "Not allowed", problem: "Threshold cannot warn you before a limit.",
                      fix: "Allow notifications") { Task { await model.requestNotifications() } }
        }
    }

    private func openSettings() { openURL(URL(string: UIApplication.openSettingsURLString)!) }
}

private struct AccessRow: View {
    let title: LocalizedStringKey
    let symbol: String
    let status: LocalizedStringKey
    var problem: LocalizedStringKey?
    var fix: LocalizedStringKey?
    var run: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent { Text(status).foregroundStyle(Palette.secondary) } label: { Label(title, systemImage: symbol) }
            if let problem { Text(problem).font(.subheadline).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true) }
            // Borderless, or a tap anywhere in the row would press it.
            if let fix { Button(fix, action: run).buttonStyle(.borderless).frame(minHeight: 36) }
        }
    }
}

struct PhotosSection: View {
    @Environment(AppModel.self) private var model

    private var isRunning: Bool { if case .running = model.photoScan { true } else { false } }
    private var canRead: Bool { [.granted, .limited].contains(model.photoPermission) }

    var body: some View {
        Section {
            Button { Task { await model.scanPhotos(full: true) } } label: { Label("Read all the photos again", systemImage: "arrow.clockwise") }
                .disabled(isRunning || !canRead)
            switch model.photoScan {
            case .idle: EmptyView()
            case .running, .finished: PhotoScanProgress()
            case .failed(let reason):
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your photos could not be read")
                    Text(verbatim: reason).font(.subheadline).foregroundStyle(Palette.secondary)
                }
            }
        } footer: {
            Text("Useful after you add old photos or correct their place. Days known only from photos that are no longer in the library are forgotten. Your corrections stay.").foregroundStyle(Palette.secondary)
        }
    }
}

struct GapSection: View {
    @State private var length: Int?
    @Environment(AppModel.self) private var model

    private var value: Int { length ?? model.archive.settings.ledger.longestInferredGap }

    var body: some View {
        Section {
            Stepper(value: Binding { value } set: { length = $0 }, in: 3...30) {
                Text("Fill gaps of up to \(value) days").monospacedDigit()
            }
            LabeledContent("Filled in now") { Text("\(model.ledger.records.count { $0.status == .inferred }) days").monospacedDigit().foregroundStyle(Palette.secondary) }
            LabeledContent("Left for you to check") { Text("\(model.ledger.records.count(where: \.isToCheck)) days").monospacedDigit().foregroundStyle(Palette.secondary) }
        } header: {
            Text("Days without a trace").foregroundStyle(Palette.secondary)
        } footer: {
            Text("When you were in the same country before and after a gap, the days in between count there. In a longer gap, or when the country changed, each day counts for the most likely country and stays “to check” until you confirm it.").foregroundStyle(Palette.secondary)
        }
        // A held stepper goes through many values, and each one counts every day again.
        .task(id: length) {
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { commit() }
        }
        .onDisappear(perform: commit)
    }

    private func commit() {
        if let length, length != model.archive.settings.ledger.longestInferredGap { model.setLongestInferredGap(length) }
        length = nil
    }
}

struct AlertsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            Toggle(isOn: Binding { model.archive.settings.alertsEnabled } set: { set($0) }) { Label("Alerts before a limit", systemImage: "bell.badge") }
                .tint(Palette.control)
        } footer: {
            if model.archive.settings.alertsEnabled, model.notificationPermission == .denied {
                Text("No alert can come while notifications are not allowed. Repair this under “Access”.").foregroundStyle(Palette.secondary)
            } else {
                Text("Each limit has its own alerts: change them in the limit itself.").foregroundStyle(Palette.secondary)
            }
        }
    }

    private func set(_ on: Bool) {
        model.setAlerts(on)
        if on, model.notificationPermission == .notAsked { Task { await model.requestNotifications() } }
    }
}

struct AboutSection: View {
    @Environment(AppModel.self) private var model
    private static let repository = "https://github.com/franklintra/threshold"
    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }

    var body: some View {
        Section {
            if model.isCloudOn {
                Label("Your data stays on your devices and in your iCloud", systemImage: "lock")
            } else {
                Label(UIDevice.current.userInterfaceIdiom == .pad ? "Your data stays on this iPad" : "Your data stays on this iPhone", systemImage: "lock")
            }
            link("Source code", "chevron.left.forwardslash.chevron.right", "")
            link("MIT licence", "doc.text", "/blob/main/LICENSE")
            link("Where the borders come from", "map", "/blob/main/docs/data.md")
            LabeledContent("Version", value: version)
        } header: {
            Text("About").foregroundStyle(Palette.secondary)
        } footer: {
            Text("Threshold counts days. It gives no tax or legal advice: most laws look at more than days, and they change. Ask an adviser before you decide.").foregroundStyle(Palette.secondary)
        }
    }

    private func link(_ title: LocalizedStringKey, _ symbol: String, _ path: String) -> some View {
        Link(destination: URL(string: Self.repository + path)!) { Label(title, systemImage: symbol) }
    }
}
