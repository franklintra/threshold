import CoreGraphics
import Foundation
import ThresholdKit

/// The report for an authority or an accountant. It reads in black and white; the colours only help.
struct PresencePDF: Sendable {
    enum Paper: Sendable {
        case a4, letter
        /// The regions that print on US Letter.
        init(region: Locale.Region?) {
            self = ["US", "CA", "MX", "PH", "CL", "CO", "VE", "CR", "GT", "NI", "PA", "SV", "HN", "DO", "PR"].contains(region?.identifier) ? .letter : .a4
        }
        var size: CGSize { self == .a4 ? CGSize(width: 595.28, height: 841.89) : CGSize(width: 612, height: 792) }
    }
    struct Limit: Sendable {
        var rule: Rule
        /// On the last day of the report.
        var evaluation: RuleEvaluation
        /// Only when the rule still says what the law of the preset says.
        var preset: RulePreset?
    }

    var report: PresenceReport
    var sightings: [Sighting] = []
    var overrides: [DayOverride] = []
    var limits: [Limit] = []
    var colors: [CountryCode: Ink]
    var longestGap: Int
    var language: ReportLanguage
    var paper: Paper
    var person = ""
    var showsDays = false
    var showsPositions = false
    var version: String
    var made: Day

    var title: String { language.text(localized: "Days of presence by country") }

    /// Writes the file and returns its number of pages. It may run on any thread, and stops when its task is cancelled.
    @discardableResult func write(to url: URL, progress: (Double) -> Void = { _ in }) throws -> Int {
        let layout = Layout(self)
        try layout.fill { progress($0 * 0.6) }
        let pages = PageFlow.pages(layout.blocks.map(\.item), headers: layout.headers.map(\.height), height: Layout.textHeight(paper))

        var box = CGRect(origin: .zero, size: paper.size)
        var info: [CFString: Any] = [kCGPDFContextTitle: "\(title), \(language.period(report.range))", kCGPDFContextCreator: "Threshold \(version)", kCGPDFContextSubject: title]
        if !person.isEmpty { info[kCGPDFContextAuthor] = person }
        guard let context = CGContext(url as CFURL, mediaBox: &box, info as CFDictionary) else { throw CocoaError(.fileWriteUnknown) }
        defer { context.closePDF() }
        for (i, page) in pages.enumerated() {
            try Task.checkCancellation()
            context.beginPDFPage(nil)
            context.translateBy(x: 0, y: box.height)
            context.scaleBy(x: 1, y: -1)
            layout.drawFrame(page: i + 1, of: pages.count, in: context)
            for piece in page {
                let y = Layout.top + piece.y
                switch piece.content {
                case .item(let n): layout.blocks[n].draw(context, y)
                case .header(let n): layout.headers[n].draw(context, y)
                }
            }
            context.endPDFPage()
            progress(0.6 + 0.4 * Double(i + 1) / Double(pages.count))
        }
        return pages.count
    }
}

/// The blocks of a report, top to bottom, before they are put on pages.
private final class Layout {
    struct Block {
        var item: PageFlow.Item
        /// Draws at this distance from the top of the page.
        var draw: (CGContext, CGFloat) -> Void
    }
    struct Header {
        var height: CGFloat
        var draw: (CGContext, CGFloat) -> Void
    }
    struct Column {
        var title: String
        var width: CGFloat
        var align = TextBlock.Align.left
    }
    struct Cell {
        var text: String
        var type: Typesetter?
        /// One colour, or two for a day that began elsewhere.
        var swatch: [Ink]
        init(_ text: String, _ type: Typesetter? = nil, swatch: [Ink] = []) { self.text = text; self.type = type; self.swatch = swatch }
    }

    static let top: CGFloat = 62, side: CGFloat = 50, bottom: CGFloat = 58
    static func textHeight(_ paper: PresencePDF.Paper) -> CGFloat { paper.size.height - top - bottom }

    private(set) var blocks: [Block] = []
    private(set) var headers: [Header] = []
    private let pdf: PresencePDF
    private let words: ReportLanguage
    private var report: PresenceReport { pdf.report }
    private let width: CGFloat

    private let titleType = Typesetter(23, .bold)
    private let sectionType = Typesetter(13, .bold)
    private let strong = Typesetter(9.5, .medium)
    private let body = Typesetter(9.5)
    private let soft = Typesetter(9.5, .regular, .soft)
    private let small = Typesetter(8, .regular, .soft)
    private let smallInk = Typesetter(8)
    private let smallStrong = Typesetter(8, .medium)
    private let columnType = Typesetter(8, .medium, .soft)
    private let tiny = Typesetter(6.5, .regular, .soft)

    init(_ pdf: PresencePDF) {
        self.pdf = pdf
        words = pdf.language
        width = pdf.paper.size.width - 2 * Self.side
    }

    func fill(progress: (Double) -> Void) throws {
        opening()
        try totals()
        mosaics()
        limits()
        try stays()
        if pdf.showsDays { try days(progress: progress) }
        notes()
        progress(1)
    }

    // MARK: Parts

    private func opening() {
        text(pdf.title, titleType)
        var facts = [(words.text(localized: "Period"), words.period(report.range))]
        if !pdf.person.isEmpty { facts.insert((words.text(localized: "Name"), pdf.person), at: 0) }
        if let countries = report.scope.countries {
            facts.append((words.text(localized: "Countries"), words.names(countries.sorted { words.name($0) < words.name($1) })))
        }
        facts.append((words.text(localized: "Made on"), words.date(pdf.made)))
        facts.append((words.text(localized: "Made with"), "Threshold \(pdf.version)"))
        let labels = facts.map { TextBlock($0.0, soft) }, indent = (labels.map(\.used).max() ?? 0) + 18
        for (i, fact) in facts.enumerated() {
            let value = TextBlock(fact.1, i == 0 ? strong : body, width: width - indent)
            add(value.height + 2, gap: i == 0 ? 12 : 0) { context, y in
                labels[i].draw(in: context, x: Self.side, y: y)
                value.draw(in: context, x: Self.side + indent, y: y)
            }
        }
    }

    private func totals() throws {
        section(words.text(localized: "Days per country"))
        let number: CGFloat = 62, columns = [Column(title: words.text(localized: "Country"), width: width - 5 * number)]
            + [words.text(localized: "Days"), words.text(localized: "Seen"), words.text(localized: "Inferred"), words.text(localized: "To check"), words.text(localized: "By hand")]
            .map { Column(title: $0, width: number, align: .right) }
        let rows = report.totals.filter { $0.count.days > 0 }.map { total in
            let c = total.count
            return [Cell(words.name(total.country), strong, swatch: [ink(total.country)]), Cell(format(c.days), strong)]
                + [c.seen, c.inferred, c.toCheck, c.byHand].map { Cell($0 == 0 ? "–" : format($0), $0 == 0 ? soft : body) }
        }
        if rows.isEmpty { text(words.text(localized: "No day is counted in this period."), body, gap: 4) } else { try table(columns, rows, padding: 4) }

        var facts: [String] = [words.text(localized: "Days in the period: \(length(report.range)). Days with at least one country: \(report.counted).")]
        if report.crossings > 0 { facts.append(words.text(localized: "Days with several countries: \(report.crossings). Each one counts in every country of that day, so the column can add up to more than the period.")) }
        if report.toCheck > 0 {
            var fact = words.text(localized: "Days to check: \(report.toCheck).")
            switch report.toCheckNowhere {
            case 0: fact += " " + words.text(localized: "They count in the most likely country.")
            case report.toCheck: fact += " " + words.text(localized: "They count in no country.")
            default: fact += " " + words.text(localized: "\(report.toCheckNowhere) of them count in no country, the others in the most likely one.")
            }
            let possible = report.totals.filter { $0.possible > 0 }.map { unbroken("\(words.name($0.country)) +\(format($0.possible))") }.joined(separator: ", ")
            if !possible.isEmpty { fact += " " + words.text(localized: "If they were spent elsewhere, they would add at most: \(possible).") }
            facts.append(fact)
        }
        if report.nowhere > 0 { facts.append(words.text(localized: "Days set by hand to count in no country: \(report.nowhere).")) }
        if report.elsewhere > 0 { facts.append(words.text(localized: "Days outside the countries of this report: \(report.elsewhere).")) }
        if report.unknown > 0 { facts.append(words.text(localized: "Days without any information: \(report.unknown).")) }
        for (i, fact) in facts.enumerated() { text(fact, small, gap: i == 0 ? 7 : 1) }
    }

    private func mosaics() {
        let years = Array(report.range.lowerBound.year...report.range.upperBound.year)
        section(words.text(localized: "Calendar"))
        let space: CGFloat = 22, isSingle = years.count == 1, part = isSingle ? width : (width - space) / 2
        // Several years can take more than a page, so the key comes first.
        if !isSingle { legend() }
        for start in stride(from: 0, to: years.count, by: 2) {
            let grids = years[start..<min(start + 2, years.count)].map { YearGrid(year: $0, width: part, margin: isSingle ? 30 : 20, top: isSingle ? 12 : 9) }
            let titles = grids.map { grid in
                let days = report.ledger.tallies(in: grid.days).filter { $0.value.days > 0 }.sorted { ($1.value.days, $0.key) < ($0.value.days, $1.key) }
                return (TextBlock(String(grid.year), strong), TextBlock(days.map { unbroken("\(words.name($0.key)) \(format($0.value.days))") }.joined(separator: " · "), small, width: part))
            }
            // The table above already gives the days of a single year.
            let head = isSingle ? 0 : 15 + (titles.map(\.1.height).max() ?? 0) + 4
            add(head + grids[0].height, gap: start == 0 && isSingle ? 4 : 16) { [self] context, y in
                for (i, grid) in grids.enumerated() {
                    let x = Self.side + CGFloat(i) * (part + space)
                    if !isSingle {
                        titles[i].0.draw(in: context, x: x, y: y)
                        titles[i].1.draw(in: context, x: x, y: y + 15)
                    }
                    draw(grid, in: context, x: x, y: y + head)
                }
            }
        }
        if isSingle { legend() }
    }

    private func draw(_ grid: YearGrid, in context: CGContext, x: CGFloat, y: CGFloat) {
        let label = grid.side > 9 ? small : tiny
        for date in [1, 5, 10, 15, 20, 25, 31] {
            let square = grid.square(month: 1, dayOfMonth: date)
            TextBlock(String(date), tiny, width: 20, align: .center).draw(in: context, x: x + square.midX - 10, y: y + grid.top - 10)
        }
        for month in 1...12 {
            let square = grid.square(month: month, dayOfMonth: 1)
            TextBlock(words.date(Day(grid.year, month, 1), grid.side > 9 ? .init().month(.abbreviated) : .init().month(.narrow)), label)
                .draw(in: context, x: x, y: y + square.midY - label.style.leading / 2)
        }
        for day in stride(from: grid.days.lowerBound, through: grid.days.upperBound, by: 1) {
            draw(report.ledger[day], in: grid.square(of: day).offsetBy(dx: x, dy: y), context)
        }
    }

    /// Seen or by hand: full. Inferred: paler. To check: paler with an outline, which a black and white print keeps.
    private func draw(_ record: DayRecord, in square: CGRect, _ context: CGContext) {
        let radius = square.width * 0.2
        let line = max(0.7, square.width * 0.13)
        guard let last = record.countries.last else {
            context.fill(square, radius: radius, record.isToCheck ? .white : .empty)
            return record.isToCheck ? context.outline(square, radius: radius, width: line, .soft) : ()
        }
        func paint(_ square: CGRect, _ radius: CGFloat, _ shade: (CountryCode) -> Ink) {
            context.fill(square, radius: radius, shade(last))
            if let first = record.countries.first, first != last { half(square, radius, shade(first), context) }
        }
        func pale(_ country: CountryCode) -> Ink { ink(country).paler(0.42) }
        guard record.isToCheck else { return paint(square, radius) { record.isCertain(in: $0) ? ink($0) : pale($0) } }
        paint(square, radius, ink)
        paint(square.insetBy(dx: line, dy: line), max(0, radius - line), pale)
    }
    /// The upper left half: where the day began.
    private func half(_ square: CGRect, _ radius: CGFloat, _ ink: Ink, _ context: CGContext) {
        context.saveGState()
        context.addPath(CGPath(roundedRect: square, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.clip()
        context.setFillColor(ink.color)
        context.addLines(between: [CGPoint(x: square.minX, y: square.minY), CGPoint(x: square.maxX, y: square.minY), CGPoint(x: square.minX, y: square.maxY)])
        context.fillPath()
        context.restoreGState()
    }
    private func ink(_ country: CountryCode) -> Ink { pdf.colors[country] ?? .soft }

    private func legend() {
        typealias Mark = (CGRect, CGContext) -> Void
        let radius: CGFloat = 1.6, gray = Ink(gray: 0.45)
        var entries: [(Mark, String)] = report.totals.filter { $0.count.days > 0 }.map { total in
            let color = ink(total.country)
            return ({ $1.fill($0, radius: radius, color) }, words.name(total.country))
        }
        let countries = entries.count
        let records = report.ledger.records, statuses = Set(records.map(\.status))
        entries.append(({ $1.fill($0, radius: radius, gray) }, statuses.contains(.manual) ? words.text(localized: "Day seen or set by hand") : words.text(localized: "Day seen")))
        if records.contains(where: { record in record.countries.contains(where: record.isInferred) }) { entries.append(({ $1.fill($0, radius: radius, gray.paler(0.42)) }, words.text(localized: "Day inferred"))) }
        if report.toCheck > 0 {
            entries.append(({ $1.fill($0, radius: radius, gray.paler(0.42)); $1.outline($0, radius: radius, width: 1, gray) }, words.text(localized: "Day to check")))
        }
        if report.crossings > 0 {
            entries.append(({ [self] in $1.fill($0, radius: radius, gray); half($0, radius, Ink(gray: 0.15), $1) }, words.text(localized: "Two countries on the same day")))
        }
        entries.append(({ $1.fill($0, radius: radius, .empty) }, words.text(localized: "Day not counted")))

        // Lines of entries, the countries first and the signs on a line of their own.
        var lines: [[(Mark, TextBlock, CGFloat)]] = [[]], x: CGFloat = 0
        for (i, entry) in entries.enumerated() {
            let label = TextBlock(entry.1, smallInk), size = 12 + label.used
            if i == countries || x + size > width, !lines[lines.count - 1].isEmpty { lines.append([]); x = 0 }
            lines[lines.count - 1].append((entry.0, label, x))
            x += size + 14
        }
        for (i, line) in lines.enumerated() {
            add(13, gap: i > 0 ? 0 : report.range.lowerBound.year == report.range.upperBound.year ? 10 : 4) { context, y in
                for (mark, label, x) in line {
                    mark(CGRect(x: Self.side + x, y: y + 1.5, width: 8, height: 8), context)
                    label.draw(in: context, x: Self.side + x + 12, y: y)
                }
            }
        }
    }

    private func limits() {
        guard !pdf.limits.isEmpty else { return }
        section(words.text(localized: "Limits"), note: words.text(localized: "State on \(words.date(report.range.upperBound))."))
        for (i, limit) in pdf.limits.enumerated() {
            let rule = limit.rule, e = limit.evaluation
            let count = e.unchecked > 0 ? words.text(localized: "\(e.used) of \(e.limit) days, \(e.unchecked) to check") : words.text(localized: "\(e.used) of \(e.limit) days")
            let value = TextBlock(count, strong, width: 190, align: .right)
            let name = TextBlock(words.title(of: rule), strong, width: width - 200)
            let spread = e.unchecked + e.possible > 0 ? " " + words.text(localized: "Depending on the days to check, the count goes from \(e.used - e.unchecked) to \(e.used + e.possible).") : ""
            let state = TextBlock(words.state(of: rule, e) + spread, smallInk, width: width)
            let terms = TextBlock([words.countries(of: rule), words.window(of: rule), words.counting(of: rule)].joined(separator: " · "), small, width: width)
            let source = TextBlock(limit.preset.map { words.text(localized: "Official source, read on \(words.date($0.checked)): \($0.source.absoluteString)") }
                ?? words.text(localized: "Limit chosen by the user, without an official source."), small, width: width)
            let height = name.height + state.height + terms.height + source.height + 12, page = pdf.paper.size.height
            add(height, gap: i == 0 ? 4 : 0) { [width] context, y in
                context.fill(CGRect(x: Self.side, y: y, width: width, height: 0.5), .line)
                var y = y + 6
                name.draw(in: context, x: Self.side, y: y)
                value.draw(in: context, x: Self.side + width - value.width, y: y)
                y += name.height
                for block in [state, terms, source] { block.draw(in: context, x: Self.side, y: y); y += block.height }
                // Links are in the space of the page, with the origin at the bottom.
                if let url = limit.preset?.source { context.setURL(url as CFURL, for: CGRect(x: Self.side, y: page - y, width: width, height: source.height)) }
            }
        }
    }

    private func stays() throws {
        section(words.text(localized: "Stays"))
        struct Row { var first: Day; var cells: [Cell] }
        let hasChecks = report.stays.contains { $0.count.toCheck > 0 }
        var rows = report.stays.map { line in
            Row(first: line.stay.first, cells: [
                Cell(words.name(line.stay.country), body, swatch: [ink(line.stay.country)]),
                Cell(words.date(line.stay.first) + (line.startsBefore ? " *" : "")), Cell(words.date(line.stay.last) + (line.endsAfter ? " *" : "")),
                Cell(format(line.count.days))] + (hasChecks ? [Cell(line.count.toCheck == 0 ? "–" : format(line.count.toCheck), line.count.toCheck == 0 ? soft : body)] : []))
        }
        // A hole between two stays must not pass for a stay that was forgotten.
        rows += report.gaps.map { gap in
            let maybe = Array(Set(report.ledger.records(in: gap).flatMap(\.candidates))).sorted { words.name($0) < words.name($1) }
            return Row(first: gap.lowerBound, cells: [
                Cell(maybe.isEmpty ? words.text(localized: "To check") : words.text(localized: "To check: \(words.names(maybe, or: true))"), soft),
                Cell(words.date(gap.lowerBound), soft), Cell(words.date(gap.upperBound), soft), Cell(format(length(gap)), soft)] + (hasChecks ? [Cell(format(length(gap)), soft)] : []))
        }
        guard !rows.isEmpty else { return text(words.text(localized: "There is no stay in this period."), body, gap: 4) }
        let number: CGFloat = 58, date: CGFloat = 118, rest = width - 2 * date - number * (hasChecks ? 2 : 1)
        try table([Column(title: words.text(localized: "Country"), width: rest), Column(title: words.text(localized: "First day"), width: date), Column(title: words.text(localized: "Last day"), width: date),
               Column(title: words.text(localized: "Days"), width: number, align: .right)] + (hasChecks ? [Column(title: words.text(localized: "To check"), width: number, align: .right)] : []),
              rows.sorted { $0.first < $1.first }.map(\.cells), padding: 3)
        if report.stays.contains(where: { $0.startsBefore || $0.endsAfter }) {
            text("* " + words.text(localized: "The stay goes on outside the period. Only its days in the period are counted."), small, gap: 6)
        }
    }

    private func days(progress: (Double) -> Void) throws {
        let lines = report.days(sightings: pdf.sightings, overrides: pdf.overrides)
        section(words.text(localized: "Day by day"), note: words.text(localized: "Under “Proofs”: the time of the first and of the last one of the day, on the clocks of the place."))
        guard !lines.isEmpty else { return text(words.text(localized: "No day is counted in this period."), body, gap: 4) }
        let position: CGFloat = pdf.showsPositions ? 66 : 0
        let widths: [CGFloat] = [84, 0, 116, 72, pdf.showsPositions ? 78 : 96]
        let columns = [
            Column(title: words.text(localized: "Date"), width: widths[0]), Column(title: words.text(localized: "Country"), width: width - widths.reduce(0, +) - position),
            Column(title: words.text(localized: "Source"), width: widths[2]), Column(title: words.text(localized: "Proofs"), width: widths[3]),
            Column(title: words.text(localized: "Town"), width: widths[4]),
        ] + (pdf.showsPositions ? [Column(title: words.text(localized: "Position"), width: position)] : [])
        let style = Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated).year()
        var rows: [[Cell]] = [], strongLines: Set<Int> = []
        for (i, line) in lines.enumerated() {
            if i % 100 == 0 { try Task.checkCancellation(); progress(0.5 * Double(i) / Double(lines.count)) }
            if i > 0, line.record.day.month != lines[i - 1].record.day.month { strongLines.insert(i) }
            let isOpen = line.basis == .toCheck
            let country = line.record.countries.isEmpty ? (isOpen ? words.text(localized: "Unknown") : words.text(localized: "No country")) : line.record.countries.map(words.name).joined(separator: ", ")
            let times = [line.first?.time, line.last?.time].compactMap { $0 }.reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }
            rows.append([Cell(words.date(line.record.day, style), smallInk), Cell(country, line.record.countries.isEmpty ? small : smallStrong, swatch: line.record.countries.map(ink)),
                         Cell(words.source(line), isOpen ? smallStrong : small), Cell(line.first == nil ? "–" : times.joined(separator: " – "), small), Cell(line.places.joined(separator: ", "), small)]
                + (pdf.showsPositions ? [Cell(line.positions.joined(separator: "\n"), small)] : []))
        }
        try table(columns, rows, padding: 2, strongLines: strongLines) { done in
            try Task.checkCancellation()
            progress(0.5 + 0.5 * done)
        }
    }

    private func notes() {
        section(words.text(localized: "How the days are counted"))
        var notes = [
            words.text(localized: "A day is a date on the calendar of the place. A day with a border crossing counts in every country of that day."),
            words.text(localized: "Seen: that day, the phone recorded its location, or a photo was taken that holds its place."),
            words.text(localized: "Inferred: nothing was recorded that day. The days before and after are in the same country, and the gap is no longer than \(words.days(pdf.longestGap)). After the last proof, the last country is kept for the same time."),
            words.text(localized: "Also inferred: a country on the day of a journey. When the proofs of two days in a row are in different countries, the journey took place on one of these days, and the day with more time for it counts in both."),
            words.text(localized: "To check: no proof places the day. The gap is too long, the country changed, or a lone photo contradicts the days around it. The day counts in the most likely country: the one on both sides, or the nearer one, and both on the day in the middle of a gap between two countries."),
            words.text(localized: "By hand: the user gave the country of the day. It replaces what the phone recorded."),
        ]
        if report.scope.countries != nil { notes.append(words.text(localized: "This report covers only the countries named on its first page. Days elsewhere are left out.")) }
        notes.append(words.text(localized: "The records come from a personal phone and stay on it. No third party has checked this document."))
        for (i, note) in notes.enumerated() { text(note, small, gap: i == 0 ? 2 : 4) }
        text(words.text(localized: "This document counts days: it is not tax or legal advice, and it does not by itself establish a residence."), smallStrong, gap: 9)
    }

    // MARK: Page frame

    func drawFrame(page: Int, of count: Int, in context: CGContext) {
        let size = pdf.paper.size, foot = size.height - 38
        if page > 1 {
            TextBlock(pdf.title, small).draw(in: context, x: Self.side, y: 30)
            TextBlock(([pdf.person].filter { !$0.isEmpty } + [words.period(report.range)]).joined(separator: " · "), small, width: width, align: .right).draw(in: context, x: Self.side, y: 30)
            context.fill(CGRect(x: Self.side, y: 45, width: width, height: 0.5), .line)
        }
        TextBlock("Threshold \(pdf.version) · \(words.date(pdf.made))", small).draw(in: context, x: Self.side, y: foot)
        TextBlock(words.text(localized: "Page \(page) of \(count)"), small, width: width, align: .right).draw(in: context, x: Self.side, y: foot)
    }

    // MARK: Blocks

    private func add(_ height: CGFloat, gap: CGFloat = 0, keepsWithNext: Bool = false, header: Int? = nil, draw: @escaping (CGContext, CGFloat) -> Void) {
        blocks.append(Block(item: .init(height: height, gap: gap, keepsWithNext: keepsWithNext, header: header), draw: draw))
    }
    private func text(_ text: String, _ type: Typesetter, gap: CGFloat = 0, keepsWithNext: Bool = false) {
        let block = TextBlock(text, type, width: width)
        add(block.height, gap: gap, keepsWithNext: keepsWithNext) { block.draw(in: $0, x: Self.side, y: $1) }
    }
    private func section(_ title: String, note: String? = nil) {
        text(title, sectionType, gap: 24, keepsWithNext: true)
        if let note { text(note, small, gap: 1, keepsWithNext: true) }
    }

    private func table(_ columns: [Column], _ rows: [[Cell]], padding: CGFloat, strongLines: Set<Int> = [], progress: (Double) throws -> Void = { _ in }) throws {
        let edges = columns.reduce(into: [Self.side]) { $0.append($0.last! + $1.width) }
        let space: CGFloat = 8, swatch: CGFloat = 7
        /// A right column touches the right edge; the others leave a space before the next one.
        func inner(_ i: Int) -> CGFloat { columns[i].width - (columns[i].align == .right || i == columns.count - 1 ? 0 : space) }
        let titles = columns.indices.map { TextBlock(columns[$0].title, columnType, width: inner($0), align: columns[$0].align) }
        let titleHeight = titles.map(\.height).max() ?? 0, headerHeight = titleHeight + 9
        headers.append(Header(height: headerHeight) { [width] context, y in
            for (i, title) in titles.enumerated() { title.draw(in: context, x: edges[i], y: y + 4 + titleHeight - title.height) }
            context.fill(CGRect(x: Self.side, y: y + headerHeight - 0.8, width: width, height: 0.8), .soft)
        })
        let header = headers.count - 1
        for (n, row) in rows.enumerated() {
            if n % 100 == 0 { try progress(Double(n) / Double(rows.count)) }
            let cells = row.enumerated().map { i, cell in
                TextBlock(cell.text, cell.type ?? body, width: inner(i) - (cell.swatch.isEmpty ? 0 : swatch + 6), align: columns[i].align)
            }
            let height = (cells.map(\.height).max() ?? 0) + 2 * padding
            let isLast = n == rows.count - 1, line = strongLines.contains(n + 1) ? Ink.soft : .line
            // Two rows at least under a header, unless there is only one.
            add(height, gap: n == 0 ? 2 : 0, keepsWithNext: n == 0 && rows.count > 1, header: header) { [self] context, y in
                for (i, cell) in cells.enumerated() {
                    var x = edges[i]
                    if let last = row[i].swatch.last {
                        let line = (row[i].type ?? body).style.leading, square = CGRect(x: x, y: y + padding + (line - swatch) / 2, width: swatch, height: swatch)
                        context.fill(square, radius: 1.5, last)
                        if let first = row[i].swatch.first, first != last { half(square, 1.5, first, context) }
                        x += swatch + 6
                    }
                    cell.draw(in: context, x: x, y: y + padding)
                }
                if !isLast { context.fill(CGRect(x: Self.side, y: y + height - 0.4, width: width, height: 0.4), line) }
            }
        }
    }

    private func unbroken(_ text: String) -> String { text.replacingOccurrences(of: " ", with: "\u{A0}") }
    private func length(_ range: ClosedRange<Day>) -> Int { range.lowerBound.distance(to: range.upperBound) + 1 }
    private func format(_ number: Int) -> String { number.formatted(.number.locale(words.locale)) }
}

// MARK: Limits in words

private extension ReportLanguage {
    func title(of rule: Rule) -> String {
        if !rule.name.isEmpty { return rule.name }
        if let preset = RuleCatalog.preset(rule.presetID) { return text(localized: String.LocalizationValue(preset.name)) }
        return names(rule.countries)
    }
    func countries(of rule: Rule) -> String {
        rule.countries.count > 3 && Set(rule.countries) == Set(RuleCatalog.schengen) ? text(localized: "Schengen area") : names(rule.countries)
    }
    func window(of rule: Rule) -> String {
        switch rule.window {
        case .year(1, 1): text(localized: "Calendar year")
        case .year(let month, let day): text(localized: "Year from \(date(Day(2024, month, day), .init().day().month(.wide)))")
        case .rolling(let days): text(localized: "Last \(days) days")
        case .rollingMonths(let count): text(localized: "Last \(count) months")
        case .since(let day): text(localized: "Since \(date(day))")
        case .substantialPresence: text(localized: "The current year, a third of the year before and a sixth of the one before it")
        }
    }
    func counting(of rule: Rule) -> String {
        rule.counting == .anyPart ? text(localized: "Any part of a day counts") : text(localized: "The country at midnight counts")
    }
    func state(of rule: Rule, _ e: RuleEvaluation) -> String {
        if rule.goal == .reach { return e.remaining == 0 ? text(localized: "The number of days is reached.") : text(localized: "\(e.remaining) days are missing.") }
        if e.used > e.limit, e.state == .exceeded { return text(localized: "The limit is exceeded by \(e.used - e.limit) days.") }
        if e.remaining > 0 { return text(localized: "\(e.remaining) days remain before the limit.") }
        // Enough days over three years, and too few in the last one.
        if e.state == .near { return text(localized: "The total is reached, but not the minimum for the current year.") }
        return text(localized: "The limit is reached: one more day exceeds it.")
    }
}
