import PDFKit
import QuickLook
import SwiftUI
import ThresholdKit

/// The frame of every format: the preview, its options, and the share button that stays in reach.
private struct ExportPage<Output: Sendable, Preview: View, Options: View>: View {
    var format: ExportFormat
    var job: ExportJob<Output>
    var url: (Output) -> URL
    var start: () -> Void
    @ViewBuilder var preview: (Output) -> Preview
    @ViewBuilder var options: Options
    /// A file made in a blink must not show a progress bar.
    @State private var isSlow = false

    var body: some View {
        Form {
            Group {
                Section { stage.listRowInsets(EdgeInsets()) }.listRowBackground(Color.clear)
                options
            }
            .listRowBackground(Palette.surface)
        }
        .exportGround()
        .navigationTitle(format.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { share }
        .task(id: job.progress == nil) {
            isSlow = false
            guard job.progress != nil, (try? await Task.sleep(for: .milliseconds(600))) != nil else { return }
            isSlow = true
        }
        .onDisappear { if job.progress != nil { job.stop() } }
    }

    @ViewBuilder private var stage: some View {
        if let output = job.output {
            preview(output)
                .opacity(job.progress == nil ? 1 : 0.5)
                .overlay { if isSlow { making.padding(20).background(Palette.surface, in: .rect(cornerRadius: 20)).padding(24) } }
        } else if job.isStopped || job.hasFailed {
            VStack(spacing: 14) {
                Text(job.hasFailed ? "The file could not be made. Check the free space of this device, then try again." : "You stopped the file.").multilineTextAlignment(.center)
                Button("Make the file", action: start).buttonStyle(.bordered)
            }
            .foregroundStyle(Palette.secondary)
            .frame(maxWidth: .infinity, minHeight: 220).padding(.horizontal, 24)
        } else {
            VStack { if isSlow { making } }.frame(maxWidth: .infinity, minHeight: 220)
        }
    }
    private var making: some View {
        VStack(spacing: 14) {
            ProgressView(value: job.progress ?? 0) { Text("Making the file").font(.subheadline) }.tint(Palette.ink).frame(maxWidth: 220)
            Button("Cancel", role: .cancel) { job.stop() }.buttonStyle(.bordered)
        }
    }

    private var share: some View {
        Group {
            if let output = job.output, job.progress == nil {
                let file = url(output)
                ShareLink(item: file, preview: SharePreview(file.lastPathComponent, icon: Image(systemName: format.symbol))) { label }
            } else {
                Button {} label: { label }.disabled(true)
            }
        }
        .buttonStyle(.glassProminent)
        .tint(Palette.ink)
        .controlSize(.large)
        .frame(maxWidth: 480)
        .padding(.horizontal, 24).padding(.bottom, 8)
    }
    private var label: some View {
        Label("Share the file", systemImage: "square.and.arrow.up").fontWeight(.semibold).foregroundStyle(Palette.ground).frame(maxWidth: .infinity, minHeight: 30)
    }
}

// MARK: PDF

struct ReportPage: View {
    var source: ExportSource
    @State private var options = ReportOptions()
    @State private var job = ExportJob<ReportFile>()
    @State private var opened: URL?
    @Environment(AppModel.self) private var model

    var body: some View {
        ExportPage(format: .report, job: job, url: \.url, start: start) { file in
            PageStrip(file: file) { opened = file.url }
        } options: {
            Section {
                Picker("Language", selection: $options.language) { ForEach(ReportLanguage.Code.allCases) { Text(verbatim: $0.name).tag($0) } }
                LabeledContent("Name") {
                    TextField("Name", text: $options.person, prompt: Text("Optional")).multilineTextAlignment(.trailing).textContentType(.name).submitLabel(.done)
                }
            } footer: {
                Text("The name is printed on this report and not kept.").foregroundStyle(Palette.secondary)
            }
            Section {
                if !model.rules.isEmpty { Toggle("Your limits", isOn: $options.showsLimits) }
                Toggle("The list of every day", isOn: $options.showsDays)
                if options.showsDays { Toggle("Add positions", isOn: $options.showsPositions) }
            } footer: {
                Group {
                    if options.showsDays { Text("The list gives the time and the town of each proof. Positions are rounded to about a kilometre.") } else {
                        Text("With the list, the reader sees how each day is known.")
                    }
                }
                .foregroundStyle(Palette.secondary)
            }
            // The white knob must show on it, also in the dark.
            .tint(Color(light: 0x17181A, dark: 0x90928E))
        }
        .animation(.snappy, value: options.showsDays)
        .task(id: options) { start() }
        .quickLookPreview($opened)
    }

    private func start() {
        guard let pdf = source.pdf(options, colors: model.color) else { return }
        let label = source.fileLabel
        job.start(for: options) { progress in try await ExportSource.write(pdf, label: label, progress: progress) }
    }
}

/// The pages side by side; a tap opens the whole file.
private struct PageStrip: View {
    var file: ReportFile
    var open: () -> Void
    @State private var document: PDFDocument?

    var body: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    if let document { ForEach(0..<document.pageCount, id: \.self) { PageThumbnail(page: document.page(at: $0)) } }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .frame(height: PageThumbnail.size.height + 16)
            .onTapGesture(perform: open)
            Button(action: open) { Text("\(file.pages) pages, open the whole file").font(.subheadline) }.buttonStyle(.borderless).frame(minHeight: 32)
        }
        .frame(maxWidth: .infinity)
        .onChange(of: file.url, initial: true) { document = PDFDocument(url: file.url) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(file.pages) pages, open the whole file"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
    }
}

private struct PageThumbnail: View {
    var page: PDFPage?
    @Environment(\.displayScale) private var scale
    static let size = CGSize(width: 232, height: 328)

    var body: some View {
        if let page {
            let box = page.bounds(for: .mediaBox), width = Self.size.height * box.width / box.height
            Image(uiImage: page.thumbnail(of: CGSize(width: width * scale, height: Self.size.height * scale), for: .mediaBox))
                .resizable().frame(width: width, height: Self.size.height)
                .overlay { Rectangle().strokeBorder(Palette.line, lineWidth: 1) }
        }
    }
}

// MARK: CSV

struct SheetPage: View {
    private struct Choice: Hashable { var content = SheetContent.days; var separator = SheetFile.Separator(for: .current) }
    var source: ExportSource
    @State private var choice = Choice()
    @State private var job = ExportJob<SheetExport>()

    var body: some View {
        ExportPage(format: .sheet, job: job, url: \.url, start: start) { sheet in
            VStack(alignment: .leading, spacing: 10) {
                ScrollView(.horizontal) { table(sheet.head).padding(16) }
                    .scrollIndicators(.hidden)
                    .background(Palette.surface, in: .rect(cornerRadius: 20))
                Text(choice.content == .days ? "\(sheet.lines) lines, one per day" : "\(sheet.lines) lines, one per stay").font(.subheadline).foregroundStyle(Palette.secondary).padding(.horizontal, 16)
            }
        } options: {
            Section {
                Picker("One line per", selection: $choice.content) {
                    Text("Day").tag(SheetContent.days)
                    Text("Stay").tag(SheetContent.stays)
                }
                Picker("Columns separated by", selection: $choice.separator) {
                    Text("Comma").tag(SheetFile.Separator.comma)
                    Text("Semicolon").tag(SheetFile.Separator.semicolon)
                }
            } footer: {
                Text("If everything lands in one column, choose the other separator. Threshold can import the file with one line per day.").foregroundStyle(Palette.secondary)
            }
        }
        .task(id: choice) { start() }
    }

    private func table(_ rows: [[String]]) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 7) {
            ForEach(rows.indices, id: \.self) { i in
                GridRow {
                    ForEach(rows[i].indices, id: \.self) { j in
                        Text(verbatim: rows[i][j]).fontWeight(i == 0 ? .semibold : .regular).foregroundStyle(i == 0 ? Palette.ink : Palette.secondary).lineLimit(1)
                    }
                }
            }
        }
        .font(.footnote).monospacedDigit()
        .fixedSize()
    }
    private func start() {
        let source = source, choice = choice
        job.start(for: choice) { _ in try await source.sheet(choice.content, separator: choice.separator) }
    }
}

// MARK: Calendar

struct CalendarPage: View {
    var source: ExportSource
    @State private var job = ExportJob<CalendarExport>()
    @Environment(AppModel.self) private var model

    var body: some View {
        ExportPage(format: .calendar, job: job, url: \.url, start: start) { file in
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) { ForEach(file.stays.suffix(5).reversed()) { event($0) } }
                Text("\(file.stays.count) events").font(.subheadline).foregroundStyle(Palette.secondary).padding(.horizontal, 16)
            }
        } options: {
            Section {} footer: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Open the file in your calendar app, and put the events in a new calendar: you can then hide or delete them together.")
                    Text("When you import a newer file, a stay that has grown replaces the old one in most calendars.")
                    if let missing = job.output?.missing, missing > 0 { Text("Days to check that are in no event: \(missing).") }
                }
                .foregroundStyle(Palette.secondary)
            }
        }
        .task { start() }
    }

    private func event(_ line: PresenceReport.StayLine) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2).fill(model.color(line.stay.country)).frame(width: 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: "\(line.stay.country.flag) \(line.stay.country.localizedName)").foregroundStyle(Palette.ink)
                Text(verbatim: details(line)).font(.footnote).foregroundStyle(Palette.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 9).padding(.horizontal, 14)
        .fixedSize(horizontal: false, vertical: true)
        .background(Palette.surface, in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
    private func details(_ line: PresenceReport.StayLine) -> String {
        let dates = (line.stay.first...line.stay.last).formatted(year: true)
        return line.count.toCheck > 0 ? dates + " · " + String(localized: "\(line.count.toCheck) days to check") : dates
    }
    private func start() {
        let source = source
        job.start(for: source.scope) { _ in try await source.calendar() }
    }
}

// MARK: Picture

struct PicturePage: View {
    var source: ExportSource
    @State private var options: PictureOptions
    @State private var job = ExportJob<PictureFile>()
    @Environment(AppModel.self) private var model

    init(source: ExportSource) {
        self.source = source
        _options = State(initialValue: PictureOptions(year: min(source.scope.range.upperBound, source.today).year))
    }
    private var years: [Int] { Array((source.scope.range.lowerBound.year...min(source.scope.range.upperBound, source.today).year).reversed()) }

    var body: some View {
        ExportPage(format: .picture, job: job, url: \.url, start: start) { file in
            Image(uiImage: file.image).resizable().scaledToFit().frame(height: 400)
                .clipShape(.rect(cornerRadius: 16))
                .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.line, lineWidth: 1) }
                .frame(maxWidth: .infinity)
                .accessibilityLabel(Text("Picture of the year"))
        } options: {
            Section {
                if years.count > 1 { Picker("Year", selection: $options.year) { ForEach(years, id: \.self) { Text(verbatim: String($0)).tag($0) } } }
                Picker("Shape", selection: $options.shape) {
                    Text("Portrait").tag(PictureOptions.Shape.portrait)
                    Text("Story").tag(PictureOptions.Shape.story)
                }
                Picker("Look", selection: $options.isDark) {
                    Text("Light").tag(false)
                    Text("Dark").tag(true)
                }
            } footer: {
                Text("The picture always shows a whole year, up to today.").foregroundStyle(Palette.secondary)
            }
        }
        .task(id: options) { start() }
    }
    private func start() {
        let source = source, options = options, colors = model.colors
        job.start(for: options) { _ in try await source.picture(options, colors: colors) }
    }
}
