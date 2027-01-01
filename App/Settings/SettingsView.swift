import SwiftUI
import ThresholdKit
import UniformTypeIdentifiers

struct SettingsView: View {
    private enum Reading { case backup, days }
    private struct Notice {
        var title: LocalizedStringResource
        var message: LocalizedStringResource
    }
    private struct Backup {
        var data: Data
        var lastDay: Day?
    }

    @State private var export: ExportFile?
    @State private var isExporting = false
    @State private var reading = Reading.days
    @State private var isImporting = false
    @State private var backup: Backup?
    @State private var notice: Notice?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let problem = model.problem {
                        Section { Label { Text(verbatim: problem) } icon: { Image(systemName: "exclamationmark.triangle") } }
                    }
                    AccessSection()
                    PhotosSection()
                    GapSection()
                    AlertsSection()
                    exportSection
                    importSection
                    AboutSection()
                }
                .listRowBackground(Palette.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Palette.ground)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
            }
            .fileExporter(isPresented: $isExporting, document: export, contentType: export?.type ?? .json, defaultFilename: export?.name) { result in
                if case .failure = result { notice = Self.notSaved }
                export = nil
            }
            .alert(Text(notice?.title ?? ""), isPresented: isShown($notice), presenting: notice) { _ in
                Button("OK", role: .cancel) {}
            } message: { Text($0.message) }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: reading == .backup ? [.json] : [.commaSeparatedText, .plainText]) { result in
            switch result {
            case .success(let url): read(url)
            case .failure: notice = Self.notOpened
            }
        }
        .alert("Replace everything with this backup?", isPresented: isShown($backup), presenting: backup) { backup in
            Button("Replace everything", role: .destructive) { restore(backup) }
            Button("Cancel", role: .cancel) {}
        } message: { backup in
            if let day = backup.lastDay {
                Text("Its last day is \(day.formatted(.dateTime.day().month(.wide).year())). It replaces your limits, your corrections and every day found on this device. You cannot undo this.")
            } else {
                Text("This backup holds no day. It replaces your limits, your corrections and every day found on this device. You cannot undo this.")
            }
        }
    }

    // MARK: Data

    private var exportSection: some View {
        Section {
            Button { save { ExportFile(data: try model.exportJSON(), type: .json, name: "Threshold-\(model.today)") } } label: {
                Label("Export a backup", systemImage: "square.and.arrow.up")
            }
            Menu {
                Button("Every year") { save { csv(nil) } }
                ForEach(model.years, id: \.self) { year in
                    Button { save { csv(year) } } label: { Text(verbatim: String(year)) }
                }
            } label: {
                Label("Export the days as a CSV file", systemImage: "tablecells")
            }
        } header: {
            Text("Your data").foregroundStyle(Palette.secondary)
        } footer: {
            Text("The backup holds everything, places included: keep it somewhere safe. The CSV file has one line per day, for a spreadsheet or an adviser.").foregroundStyle(Palette.secondary)
        }
    }

    private var importSection: some View {
        Section {
            Button { reading = .days; isImporting = true } label: { Label("Import days from a CSV file", systemImage: "square.and.arrow.down") }
            Button { reading = .backup; isImporting = true } label: { Label("Restore a backup", systemImage: "clock.arrow.circlepath") }
            NavigationLink { EraseView() } label: { Label("Erase everything", systemImage: "trash") }
        } footer: {
            Text("Each line of the CSV file needs a date and its countries, such as 2026-03-14,CH+FR. An imported day counts as your own correction.").foregroundStyle(Palette.secondary)
        }
    }

    private func csv(_ year: Int?) -> ExportFile {
        ExportFile(data: Data(model.exportCSV(year: year).utf8), type: .commaSeparatedText, name: year.map { "Threshold-\($0)" } ?? "Threshold-days")
    }

    private func save(_ make: () throws -> ExportFile) {
        do {
            export = try make()
            isExporting = true
        } catch { notice = Self.notSaved }
    }

    private func read(_ url: URL) {
        // A file outside the app can be read only between these two calls.
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { notice = Self.notOpened; return }
        switch reading {
        case .backup:
            guard let archive = try? Export.archive(fromJSON: data) else { notice = Self.notABackup; return }
            backup = Backup(data: data, lastDay: (archive.sightings.map(\.day) + archive.overrides.map(\.day)).max())
        case .days:
            guard let count = try? model.importCSV(Self.text(data)), count > 0 else {
                notice = Notice(title: LocalizedStringResource("No day was imported"),
                                message: LocalizedStringResource("Each line needs a date and its countries, such as 2026-03-14,CH+FR. Correct the file, then import it again."))
                return
            }
            notice = Notice(title: LocalizedStringResource("Days imported"), message: LocalizedStringResource("\(count) days now count as your own corrections."))
        }
    }

    private func restore(_ backup: Backup) {
        do {
            try model.restore(backup.data)
            notice = Notice(title: LocalizedStringResource("Backup restored"), message: LocalizedStringResource("Your days and your limits are those of the backup."))
        } catch { notice = Self.notABackup }
    }

    /// Spreadsheets write UTF-8, with or without a mark at the start, or the old Windows encoding.
    private static func text(_ data: Data) -> String {
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? ""
        return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
    }

    private static let notSaved = Notice(title: LocalizedStringResource("The file was not saved"),
                                         message: LocalizedStringResource("Check the free space of this device, or choose another folder, then try again."))
    private static let notOpened = Notice(title: LocalizedStringResource("The file cannot be opened"),
                                          message: LocalizedStringResource("Copy it to this device with the Files app, then try again."))
    private static let notABackup = Notice(title: LocalizedStringResource("This is not a backup Threshold can read"),
                                           message: LocalizedStringResource("Choose a JSON file exported by Threshold. If it comes from a newer version, update the app first. Nothing was changed."))

    private func isShown<T>(_ item: Binding<T?>) -> Binding<Bool> { Binding { item.wrappedValue != nil } set: { if !$0 { item.wrappedValue = nil } } }
}

private struct ExportFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json, .commaSeparatedText]
    var data: Data
    var type: UTType
    var name: String
    init(data: Data, type: UTType, name: String) { self.data = data; self.type = type; self.name = name }
    init(configuration: ReadConfiguration) throws {
        self.init(data: configuration.file.regularFileContents ?? Data(), type: configuration.contentType, name: "")
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// Erasing takes two steps: this page, which says what goes, then a question.
private struct EraseView: View {
    @State private var isAsking = false
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Group {
                Section {
                    Label("Every day found from your location and your photos", systemImage: "square.grid.3x3")
                    Label("Every correction and note", systemImage: "pencil")
                    Label("Every limit", systemImage: "gauge.with.needle")
                } header: {
                    Text("What is erased").foregroundStyle(Palette.secondary)
                } footer: {
                    Text("Your photos stay where they are, and so do the backups you exported. If you may want these days back, export a backup first.").foregroundStyle(Palette.secondary)
                }
                Section {
                    Button("Erase everything", role: .destructive) { isAsking = true }
                }
            }
            .listRowBackground(Palette.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Palette.ground)
        .navigationTitle("Erase everything")
        .alert("Erase all your days and limits?", isPresented: $isAsking) {
            Button("Erase everything", role: .destructive) {
                model.eraseEverything()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("You cannot undo this.") }
    }
}

#Preview {
    let model = AppModel()
    model.loadDemo()
    return SettingsView().environment(model)
}
