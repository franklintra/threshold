import SwiftUI
import ThresholdKit

/// The period and the countries the user chose.
struct ExportChoice: Hashable {
    enum Period: Hashable { case year(Int), all, dates }
    var period: Period
    /// Used with `dates`.
    var first: Day, last: Day
    /// Empty: every country.
    var countries: Set<CountryCode> = []

    @MainActor init(_ model: AppModel) {
        period = .year(model.today.year)
        first = max(.startOfYear(model.today.year), model.ledger.first ?? .startOfYear(model.today.year))
        last = model.today
    }
    func scope(in ledger: Ledger, today: Day) -> ExportScope {
        let range = switch period {
        case .year(let year): Day.startOfYear(year)...Day.endOfYear(year)
        case .all: min(ledger.first ?? today, today)...today
        case .dates: min(first, last)...max(first, last)
        }
        return ExportScope(range: range, countries: countries.isEmpty ? nil : countries)
    }
    /// The period as a file name says it.
    func fileLabel(in scope: ExportScope) -> String {
        ExportName.period(period == .all ? .startOfYear(scope.range.lowerBound.year) ... .endOfYear(scope.range.upperBound.year) : scope.range)
    }
}

/// What the files are made from: a copy of the model that any thread can read.
struct ExportSource: Sendable {
    var ledger: Ledger
    var archive: Archive
    var today: Day
    var scope: ExportScope
    var fileLabel: String

    @MainActor init(_ model: AppModel, _ choice: ExportChoice) {
        ledger = model.ledger; archive = model.archive; today = model.today
        scope = choice.scope(in: model.ledger, today: model.today)
        fileLabel = choice.fileLabel(in: scope)
    }
    var report: PresenceReport? { PresenceReport(ledger: ledger, scope: scope, today: today) }
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?" }
}

/// Where a file waits to be shared. Only the last one is kept, because it says where someone was.
enum ExportFolder {
    private static let root = URL.temporaryDirectory.appending(path: "Export", directoryHint: .isDirectory)
    static func file(_ name: String) throws -> URL {
        clean()
        let folder = root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUnlessOpen])
        return folder.appending(path: name)
    }
    static func clean() { try? FileManager.default.removeItem(at: root) }
}

/// Makes one file at a time: a new choice stops the work begun for the one before.
@MainActor @Observable final class ExportJob<Output: Sendable> {
    private(set) var output: Output?
    /// nil when nothing is being made.
    private(set) var progress: Double?
    private(set) var isStopped = false
    private(set) var hasFailed = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var number = 0
    @ObservationIgnored private var made: AnyHashable?

    /// Does nothing when the file of this choice is there: a page also starts when it comes back from under another one, and a new file
    /// would remove the one that is being shared.
    func start(for choice: some Hashable, _ make: @escaping @Sendable (_ progress: @escaping @Sendable (Double) -> Void) async throws -> Output) {
        if output != nil, progress == nil, made == AnyHashable(choice) { return }
        made = AnyHashable(choice)
        task?.cancel()
        number += 1
        let mine = number
        progress = 0; isStopped = false; hasFailed = false
        task = Task {
            do {
                // Typing a name or moving a date must not start a file for each step.
                try await Task.sleep(for: .milliseconds(output == nil ? 0 : 350))
                let new = try await make { value in Task { @MainActor in if self.number == mine, self.progress != nil { self.progress = max(self.progress ?? 0, value) } } }
                guard number == mine else { return }
                output = new
            } catch is CancellationError {
                guard number == mine else { return }
            } catch {
                guard number == mine else { return }
                output = nil
                hasFailed = true
            }
            progress = nil
        }
    }
    func stop() {
        task?.cancel()
        number += 1
        progress = nil
        output = nil
        isStopped = true
    }
}

// MARK: The files

struct ReportOptions: Hashable, Sendable {
    var language = ReportLanguage.Code.ofTheApp
    var person = ""
    var showsLimits = true, showsDays = false, showsPositions = false
}
struct ReportFile: Sendable { var url: URL; var pages: Int }

extension ExportSource {
    @MainActor func pdf(_ options: ReportOptions, colors: (CountryCode) -> Color) -> PresencePDF? {
        guard let report else { return nil }
        var environment = EnvironmentValues()
        environment.colorScheme = .light
        let inks = Dictionary(uniqueKeysWithValues: report.totals.map { total in
            let color = colors(total.country).resolve(in: environment)
            return (total.country, Ink(Double(color.red), Double(color.green), Double(color.blue)))
        })
        let language = ReportLanguage(options.language)
        var pdf = PresencePDF(report: report, sightings: archive.sightings, overrides: archive.overrides, colors: inks, longestGap: archive.settings.ledger.longestInferredGap,
                              language: language, paper: .init(region: Locale.current.region), version: Self.version, made: today)
        pdf.person = options.person.trimmingCharacters(in: .whitespacesAndNewlines)
        pdf.showsDays = options.showsDays
        pdf.showsPositions = options.showsDays && options.showsPositions
        if Features.limits, options.showsLimits {
            pdf.limits = archive.rules.filter { $0.countries.contains(where: scope.includes) }.map { rule in
                .init(rule: rule, evaluation: RuleEngine.evaluate(rule, in: ledger, on: report.range.upperBound), preset: RuleCatalog.preset(rule.presetID).flatMap { rule.follows($0) ? $0 : nil })
            }
        }
        return pdf
    }
    @concurrent static func write(_ pdf: PresencePDF, label: String, progress: @escaping @Sendable (Double) -> Void) async throws -> ReportFile {
        let url = try ExportFolder.file("Threshold \(label) - \(pdf.language.text(localized: "report")).pdf")
        var shown = 0.0
        let pages = try pdf.write(to: url) { value in
            guard value - shown > 0.02 else { return }
            shown = value
            progress(value)
        }
        return ReportFile(url: url, pages: pages)
    }
}

enum SheetContent: Hashable, Sendable { case days, stays }
struct SheetExport: Sendable {
    var url: URL
    /// The titles and the first lines.
    var head: [[String]]
    var lines: Int
}

extension ExportSource {
    @concurrent func sheet(_ content: SheetContent, separator: SheetFile.Separator) async throws -> SheetExport {
        let language = ReportLanguage(.ofTheApp)
        guard let report else { throw CocoaError(.fileWriteUnknown) }
        let rows = switch content {
        case .days: SheetFile.days(report.days(sightings: archive.sightings, overrides: archive.overrides), words: language.sheetWords)
        case .stays: SheetFile.stays(report.stays, words: language.sheetWords)
        }
        try Task.checkCancellation()
        let url = try ExportFolder.file("Threshold \(fileLabel) - \(content == .days ? language.text(localized: "days") : language.text(localized: "stays")).csv")
        try SheetFile.data(rows, separator: separator).write(to: url)
        return SheetExport(url: url, head: Array(rows.prefix(9)), lines: rows.count - 1)
    }
}

struct CalendarExport: Sendable {
    var url: URL
    var stays: [PresenceReport.StayLine]
    /// Days to check that are in no event.
    var missing: Int
}

extension ExportSource {
    @concurrent func calendar() async throws -> CalendarExport {
        let words = ReportLanguage(.ofTheApp)
        guard let report else { throw CocoaError(.fileWriteUnknown) }
        let events = report.wholeStays.map { line in
            let count = line.count, country = words.name(line.stay.country)
            // The title says it only when nothing else is known; the notes always do.
            let isOpen = count.toCheck == count.days
            var notes = [words.days(count.days)]
            if count.toCheck > 0 { notes.append(words.text(localized: "To check: \(words.days(count.toCheck))")) }
            if count.inferred > 0 { notes.append(words.text(localized: "Inferred: \(words.days(count.inferred))")) }
            return CalendarFile.Event(stay: line.stay, title: "\(line.stay.country.flag) " + (isOpen ? words.text(localized: "\(country) (to check)") : country),
                                      notes: notes.joined(separator: "\n"), isTentative: isOpen)
        }
        let url = try ExportFolder.file("Threshold \(fileLabel) - \(words.text(localized: "calendar")).ics")
        try Data(CalendarFile.text(events, calendarName: "Threshold", version: Self.version).utf8).write(to: url)
        return CalendarExport(url: url, stays: report.wholeStays, missing: report.toCheckNowhere)
    }
}

struct PictureOptions: Hashable, Sendable {
    enum Shape: Hashable, Sendable { case portrait, story }
    var year: Int
    var shape = Shape.portrait
    var isDark = false
}
struct PictureFile: Sendable { var url: URL; var image: UIImage }

extension ExportSource {
    @MainActor func picture(_ options: PictureOptions, colors: [String: Int]) throws -> PictureFile {
        var source = self
        source.scope.range = .startOfYear(options.year) ... .endOfYear(options.year)
        guard let report = source.report else { throw CocoaError(.fileWriteUnknown) }
        let renderer = ImageRenderer(content: YearPicture(report: report, options: options, colors: colors).environment(\.colorScheme, options.isDark ? .dark : .light))
        // The view is 360 points wide, and the picture 1080 pixels.
        renderer.scale = 3
        renderer.isOpaque = true
        guard let image = renderer.uiImage, let data = image.pngData() else { throw CocoaError(.fileWriteUnknown) }
        let url = try ExportFolder.file("Threshold \(options.year) - \(ReportLanguage(.ofTheApp).text(localized: "picture")).png")
        try data.write(to: url)
        return PictureFile(url: url, image: image)
    }
}
