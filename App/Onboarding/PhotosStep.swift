import SwiftUI
import ThresholdKit

struct PhotosStep: View {
    let next: () -> Void
    @State private var isAsking = false
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        switch model.photoPermission {
        case .notAsked: explanation
        case .denied:
            OnboardingPage(title: "Threshold cannot see your photos",
                           text: "The count starts today. You can enter your past days yourself in the calendar.",
                           primary: .init(title: "Open Settings", run: openSettings),
                           secondary: .init(title: "Continue without it", run: next)) {
                OnboardingHint(symbol: "gear", text: "In Settings, tap “Photos”, then “Full Access”. iOS then restarts Threshold, and you come back here.").onboardingCard()
            }
        case .limited, .granted, .always, .whenInUse:
            switch model.photoScan {
            case .idle: explanation
            case .running:
                OnboardingPage(title: "Reading your photos", text: "You can go on, the reading continues.", primary: .init(title: "Continue", run: next)) {
                    PhotoScanProgress()
                    selectionOnly
                    FoundYears()
                }
            case .finished(_, days: 0, _):
                OnboardingPage(title: "No place found in your photos",
                               text: "The camera may not be allowed to save where a photo was taken. You can enter your past days yourself in the calendar.",
                               primary: .init(title: "Continue", run: next)) { selectionOnly }
            case .finished:
                OnboardingPage(title: "Here are your past days",
                               text: "A pale square is a day filled in between two known ones. An outlined square is a day without a proof: it counts for the most likely country, and you can check it later.",
                               primary: .init(title: "Continue", run: next)) {
                    PhotoScanProgress()
                    selectionOnly
                    FoundYears()
                }
            case .failed(let reason):
                OnboardingPage(title: "Your photos could not be read",
                               text: "Try again now, or later in the settings of Threshold.",
                               primary: .init(title: "Try again", run: read),
                               secondary: .init(title: "Continue without it", run: next)) {
                    Text(verbatim: reason).font(.subheadline).foregroundStyle(Palette.secondary)
                }
            }
        }
    }

    private var explanation: some View {
        OnboardingPage(title: "Find your past days in your photos",
                       text: "Most photos know when and where they were taken. Threshold reads this date and this place. It never opens the picture, and it sends nothing.",
                       primary: .init(title: "Read my photos", isBusy: isAsking, run: read),
                       secondary: .init(title: "Not now", run: next)) {
            if model.photoPermission == .notAsked {
                OnboardingHint(symbol: "photo.on.rectangle.angled", text: "Tap “Allow Full Access”. With a few selected photos, most of your trips would be missing.").onboardingCard()
            }
        }
    }

    @ViewBuilder private var selectionOnly: some View {
        if model.photoPermission == .limited {
            VStack(alignment: .leading, spacing: 8) {
                OnboardingHint(symbol: "exclamationmark.circle", text: "You chose some photos only. The trips outside this choice are missing.")
                Button("Open Settings", action: openSettings).font(.body.weight(.semibold)).frame(minHeight: 44)
            }
            .onboardingCard()
        }
    }

    private func openSettings() { openURL(URL(string: UIApplication.openSettingsURLString)!) }

    /// Days that came back from iCloud may have photos that this library does not hold yet, so only a first reading replaces everything.
    /// The task is not tied to the view, so the reading goes on when the user does.
    private func read() {
        isAsking = true
        Task {
            if model.photoPermission == .notAsked { await model.requestPhotos() }
            isAsking = false
            if [.granted, .limited].contains(model.photoPermission) { await model.scanPhotos(full: model.archive.settings.photosReadUntil == nil) }
        }
    }
}

/// How far the reading is, then what it found. Also used in the settings.
struct PhotoScanProgress: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.photoScan {
        case .running(_, total: 0):
            ProgressView().frame(maxWidth: .infinity, alignment: .leading)
        case .running(let done, let total):
            ProgressView(value: Double(min(done, total)), total: Double(total)) {} currentValueLabel: {
                Text("\(done) of \(total) photos").font(.subheadline).monospacedDigit()
            }
            .tint(Palette.ink)
        case .finished(let photos, _, let countries):
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 18) { facts(photos, countries) }
                VStack(alignment: .leading, spacing: 4) { facts(photos, countries) }
            }
            .font(.title3.weight(.semibold))
            .monospacedDigit()
        case .idle, .failed:
            EmptyView()
        }
    }

    @ViewBuilder private func facts(_ photos: Int, _ countries: Int) -> some View {
        Text("\(photos) photos").lineLimit(1)
        Text("\(model.yearsWithDays.count) years").lineLimit(1)
        Text("\(countries) countries").lineLimit(1)
    }
}

/// One small mosaic per year that has days, newest first. They appear as the reading finds them.
private struct FoundYears: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let years = model.yearsWithDays
        VStack(alignment: .leading, spacing: 16) {
            ForEach(years, id: \.self) { year in
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: String(year)).font(.subheadline.weight(.semibold)).monospacedDigit()
                    Mosaic(ledger: model.ledger, range: Day.startOfYear(year)...Day.endOfYear(year), colors: model.colors, columns: 53, spacing: 1.5)
                }
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .smooth, value: years)
    }
}

extension AppModel {
    /// `years` without those that hold only days to check.
    fileprivate var yearsWithDays: [Int] {
        years.filter { ledger.records(in: Day.startOfYear($0)...Day.endOfYear($0)).contains(where: \.counts) }
    }
}
