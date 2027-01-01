import SwiftUI
import ThresholdKit

enum ExportFormat: String, CaseIterable, Identifiable {
    case report, sheet, calendar, picture
    var id: Self { self }
    var title: LocalizedStringKey {
        switch self {
        case .report: "PDF report"
        case .sheet: "Spreadsheet (CSV)"
        case .calendar: "Calendar file (ICS)"
        case .picture: "Picture of the year"
        }
    }
    var purpose: LocalizedStringKey {
        switch self {
        case .report: "For a tax office or an accountant: the days per country, the stays, and how each day is known."
        case .sheet: "For Excel or Numbers: one line per day, or one line per stay."
        case .calendar: "For any calendar: one event for each stay."
        case .picture: "To share: your year in colour, with no date and no town."
        }
    }
    var symbol: String {
        switch self {
        case .report: "doc.text"
        case .sheet: "tablecells"
        case .calendar: "calendar"
        case .picture: "photo"
        }
    }
}

/// What to export first, then a format: each one has its page, with a preview and the share button.
struct ExportView: View {
    @State private var choice: ExportChoice?
    @State private var path: [ExportFormat] = Self.firstPath
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack(path: $path) {
            ExportForm(choice: Binding { choice ?? ExportChoice(model) } set: { choice = $0 })
                .navigationTitle("Export")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
                .navigationDestination(for: ExportFormat.self) { format in
                    let source = ExportSource(model, choice ?? ExportChoice(model))
                    switch format {
                    case .report: ReportPage(source: source)
                    case .sheet: SheetPage(source: source)
                    case .calendar: CalendarPage(source: source)
                    case .picture: PicturePage(source: source)
                    }
                }
        }
        .tint(Palette.ink)
        .onDisappear { ExportFolder.clean() }
        #if DEBUG
        .task { if Self.demo == "files" { await ExportSamples.write(model) } }
        #endif
    }

    #if DEBUG
    /// Tools/run-simulator.sh opens a format with THRESHOLD_DEMO=export/<format>, and has the samples written with export/files.
    private static var demo: String? {
        let words = (ProcessInfo.processInfo.environment["THRESHOLD_DEMO"] ?? "").split(separator: "/").map(String.init)
        return words.first == "export" && words.count == 2 ? words[1] : nil
    }
    private static var firstPath: [ExportFormat] { demo.flatMap(ExportFormat.init).map { [$0] } ?? [] }
    #else
    private static let firstPath: [ExportFormat] = []
    #endif
}

private struct ExportForm: View {
    @Binding var choice: ExportChoice
    @Environment(AppModel.self) private var model

    private var countries: [CountryCode] {
        let scope = ExportScope(range: choice.scope(in: model.ledger, today: model.today).range)
        return PresenceReport(ledger: model.ledger, scope: scope, today: model.today)?.totals.map(\.country) ?? []
    }
    private var report: PresenceReport? { PresenceReport(ledger: model.ledger, scope: choice.scope(in: model.ledger, today: model.today), today: model.today) }

    var body: some View {
        let report = report, isEmpty = (report?.counted ?? 0) + (report?.toCheck ?? 0) == 0
        Form {
            Group {
                Section {
                    Picker("Period", selection: $choice.period) {
                        ForEach(model.years, id: \.self) { Text(verbatim: String($0)).tag(ExportChoice.Period.year($0)) }
                        Divider()
                        Text("All years").tag(ExportChoice.Period.all)
                        Text("Other dates").tag(ExportChoice.Period.dates)
                    }
                    if choice.period == .dates { dates }
                    NavigationLink { ExportCountries(countries: countries, selection: $choice.countries) } label: {
                        LabeledContent("Countries") { Text(countriesText).foregroundStyle(Palette.secondary).lineLimit(2) }
                    }
                } footer: {
                    Group {
                        if isEmpty { Text("No day is counted in this period yet.") } else if let report {
                            Text(verbatim: ([String(localized: "\(report.counted) days counted")] + (report.toCheck > 0 ? [String(localized: "\(report.toCheck) days to check")] : [])).joined(separator: ", "))
                        }
                    }
                    .foregroundStyle(Palette.secondary)
                }
                Section {
                    ForEach(ExportFormat.allCases) { format in
                        NavigationLink(value: format) { FormatRow(format: format) }
                    }
                } footer: {
                    Text("To keep a copy of everything, export a backup from Settings.").foregroundStyle(Palette.secondary)
                }
                .disabled(isEmpty)
            }
            .listRowBackground(Palette.surface)
        }
        .exportGround()
        // A country that the new period does not have would leave an empty file.
        .onChange(of: countries) { _, new in choice.countries.formIntersection(new) }
    }

    private var countriesText: String {
        choice.countries.isEmpty ? String(localized: "All countries") : choice.countries.map(\.localizedName).sorted().formatted(.list(type: .and, width: .narrow))
    }

    @ViewBuilder private var dates: some View {
        let known = (model.ledger.first ?? model.today).noonUTC...model.today.noonUTC
        Group {
            DatePicker("From", selection: date($choice.first), in: known, displayedComponents: .date)
            DatePicker("To", selection: date($choice.last), in: known, displayedComponents: .date)
        }
        // A day has no time zone, and the picker must not give it one.
        .environment(\.timeZone, .gmt)
    }
    private func date(_ day: Binding<Day>) -> Binding<Date> { Binding { day.wrappedValue.noonUTC } set: { day.wrappedValue = Day($0, in: .gmt) } }
}

private struct FormatRow: View {
    var format: ExportFormat
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 28

    var body: some View {
        // Not a Label: in very large text it winds the lines around its icon.
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            if !typeSize.isAccessibilitySize { Image(systemName: format.symbol).font(.body).frame(width: iconWidth).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 3) {
                Text(format.title)
                Text(format.purpose).font(.subheadline).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(Palette.ink)
        .padding(.vertical, 4)
    }
}

private struct ExportCountries: View {
    var countries: [CountryCode]
    @Binding var selection: Set<CountryCode>
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            Group {
                Section { row(Text("All countries"), isChosen: selection.isEmpty) { selection = [] } }
                Section {
                    ForEach(countries, id: \.self) { country in
                        row(Text(verbatim: "\(country.flag)  \(country.localizedName)"), isChosen: selection.contains(country)) { selection.formSymmetricDifference([country]) }
                            .accessibilityLabel(Text(country.localizedName))
                    }
                } footer: {
                    Text("The files say nothing of the days in other countries.").foregroundStyle(Palette.secondary)
                }
            }
            .listRowBackground(Palette.surface)
        }
        .exportGround()
        .navigationTitle("Countries")
        .navigationBarTitleDisplayMode(.inline)
    }
    private func row(_ title: Text, isChosen: Bool, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            HStack {
                title.foregroundStyle(Palette.ink)
                Spacer(minLength: 8)
                if isChosen { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Palette.ink).accessibilityHidden(true) }
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

extension View {
    func exportGround() -> some View { contentMargins(.top, 12, for: .scrollContent).scrollContentBackground(.hidden).background(Palette.ground) }
}

#Preview {
    let model = AppModel()
    model.loadDemo()
    return ExportView().environment(model)
}
