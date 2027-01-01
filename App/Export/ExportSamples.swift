#if DEBUG
import SwiftUI
import ThresholdKit

/// Writes a sample of every file to the Documents folder, for Tools/run-simulator.sh. `done` comes last.
@MainActor enum ExportSamples {
    static func write(_ model: AppModel) async {
        let folder = URL.documentsDirectory.appending(path: "export", directoryHint: .isDirectory), files = FileManager.default
        try? files.removeItem(at: folder)
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            func keep(_ url: URL, _ name: String) throws { try files.copyItem(at: url, to: folder.appending(path: "\(name).\(url.pathExtension)")) }
            let source = ExportSource(model, ExportChoice(model))
            for language in ReportLanguage.Code.allCases {
                let options = ReportOptions(language: language, person: "Alex Martin", showsDays: true, showsPositions: language == .fr)
                guard let pdf = source.pdf(options, colors: model.color) else { continue }
                try keep(try await ExportSource.write(pdf, label: "2026") { _ in }.url, "report-\(language)")
            }
            for shape in [PictureOptions.Shape.portrait, .story] {
                for isDark in [false, true] {
                    try keep(try source.picture(PictureOptions(year: model.today.year, shape: shape, isDark: isDark), colors: model.colors).url, "picture-\(shape)\(isDark ? "-dark" : "")")
                }
            }
            try keep(try await source.sheet(.days, separator: .semicolon).url, "days")
            try keep(try await source.sheet(.stays, separator: .comma).url, "stays")
            try keep(try await source.calendar().url, "calendar")
        } catch {
            try? Data("\(error)".utf8).write(to: folder.appending(path: "error.txt"))
        }
        try? Data().write(to: folder.appending(path: "done"))
    }
}
#endif
