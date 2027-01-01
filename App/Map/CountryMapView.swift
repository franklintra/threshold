import SwiftUI
import ThresholdKit

/// The Map tab: the world in the colours of the days, and the list of its countries.
struct CountryMapView: View {
    @Environment(AppModel.self) private var model
    /// nil: every year, and the countries visited without a date.
    @State private var year: Int?
    @State private var isAdding = false

    var body: some View {
        NavigationStack {
            MapScreen(rows: rows, colors: model.colors, visited: Set(model.archive.settings.visited), setVisited: model.setVisited, add: { isAdding = true }, period: year, dot: dot, dotColor: model.presence.map { model.color($0.country) } ?? Palette.ink)
                .navigationTitle("Map")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { periodMenu }
                }
                .sheet(isPresented: $isAdding) {
                    CountrySheet(title: "Add a country") { country in
                        // A country without a date is in no year.
                        year = nil
                        model.setVisited(country, true)
                    }
                    .tint(Palette.ink)
                }
        }
    }

    private var periodMenu: some View {
        Menu {
            Picker("Period", selection: $year) {
                Text("All years").tag(Int?.none)
                ForEach(model.years, id: \.self) { Text(verbatim: String($0)).tag(Int?.some($0)) }
            }
        } label: {
            HStack(spacing: 4) {
                if let year { Text(verbatim: String(year)).monospacedDigit() } else { Text("All years") }
                Image(systemName: "chevron.down").font(.caption.weight(.semibold)).accessibilityHidden(true)
            }
            .foregroundStyle(Palette.ink)
        }
        .accessibilityLabel("Period")
        .accessibilityValue(year.map { Text(verbatim: String($0)) } ?? Text("All years"))
    }

    private var rows: [CountryPanel.Row] {
        var tallies: [CountryCode: Tally] = [:], visited: Set<CountryCode> = []
        if let year {
            tallies = model.ledger.tallies(in: Day.startOfYear(year)...Day.endOfYear(year))
        } else {
            if let first = model.ledger.first, let last = model.ledger.last { tallies = model.ledger.tallies(in: first...last) }
            visited = Set(model.archive.settings.visited)
            for country in visited where tallies[country] == nil { tallies[country] = Tally() }
        }
        return tallies
            .filter { $0.value.days > 0 || $0.value.possible > 0 || visited.contains($0.key) }
            .map { CountryPanel.Row(country: $0.key, tally: $0.value, isVisited: visited.contains($0.key)) }
            .sorted { ($1.tally.days, $1.tally.possible, $0.country) < ($0.tally.days, $0.tally.possible, $1.country) }
    }

    /// Where the phone was last seen in the country it is in now.
    private var dot: CGPoint? {
        guard let presence = model.presence, year == nil || year == model.today.year else { return nil }
        return model.archive.sightings.lazy.filter { $0.country == presence.country }.max { $0.instant < $1.instant }.map { MapAtlas.project($0.coordinate) }
    }
}

private struct MapScreen: View {
    var rows: [CountryPanel.Row]
    var colors: [String: Int]
    var visited: Set<CountryCode>
    var setVisited: (CountryCode, Bool) -> Void
    var add: () -> Void
    var period: Int?
    var dot: CGPoint?
    var dotColor: Color

    @State private var atlas: MapAtlas?
    @State private var camera = MapCamera()
    @State private var selection: CountryCode?
    @State private var size: PanelSize?
    /// How much a finger has moved the top of the panel.
    @GestureState private var pull: CGFloat = 0
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum PanelSize: CGFloat, CaseIterable { case low = 0.2, half = 0.46, tall = 0.9 }
    private static let sideWidth: CGFloat = 340, margin: CGFloat = 16

    var body: some View {
        GeometryReader { screen in
            let isWide = width == .regular && screen.size.width > 700
            ZStack(alignment: isWide ? .topLeading : .bottom) {
                map(covered: covered(screen, isWide: isWide)).ignoresSafeArea()
                if isWide { sidePanel } else { bottomPanel(screen) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Palette.ground)
        .task {
            guard atlas == nil else { return }
            let loaded = await MapAtlas.load()
            withAnimation(.easeOut(duration: 0.25)) { atlas = loaded }
            showAll(animated: false)
        }
        .onChange(of: period) { selection = nil; showAll(animated: true) }
        .onChange(of: Set(rows.map(\.country))) { if selection == nil, !camera.isMovedByHand { showAll(animated: true) } }
    }

    // MARK: Map

    @ViewBuilder private func map(covered: UIEdgeInsets) -> some View {
        if let atlas {
            ZStack {
                MapCanvas(atlas: atlas, camera: camera, filled: paint { $0.isFull }, outlined: paint { !$0.isFull }, selection: selection, dot: dot, dotColor: dotColor)
                MapGestures(camera: camera, mapHeight: rows.contains { $0.country.rawValue == "AQ" } ? MapAtlas.heightWithAntarctica : MapAtlas.height, covered: covered) { point, zoom in
                    tap(point, zoom: zoom, atlas: atlas)
                }
            }
            .accessibilityHidden(true)
        } else {
            Palette.ground
        }
    }

    private func paint(where matches: (CountryPanel.Row) -> Bool) -> [CountryCode: Color] {
        Dictionary(uniqueKeysWithValues: rows.filter(matches).map { ($0.country, Palette.country($0.country, in: colors)) })
    }

    private func tap(_ point: CGPoint, zoom: CGFloat, atlas: MapAtlas) {
        // A finger covers some 20 points: a disc under it wins over the large country around it.
        let discs = rows.compactMap { row in
            MapCanvas.disc(of: row.country, atlas: atlas, zoom: zoom).map { (row.country, hypot($0.x - point.x, $0.y - point.y) * zoom) }
        }
        var country = discs.filter { $0.1 < 20 }.min { $0.1 < $1.1 }?.0
        if country == nil, (0...MapAtlas.width).contains(point.x), point.y >= 0 {
            let found = CountryIndex.shared.match(MapAtlas.coordinate(at: point)).country
            if found != .internationalWaters { country = found }
        }
        selection = country == selection ? nil : country
    }

    private func select(_ country: CountryCode?) {
        selection = country
        if let country, let box = atlas?.focus[country] { camera.show(box, animated: true) } else { showAll(animated: true) }
    }

    private func showAll(animated: Bool) {
        guard let atlas else { return }
        let boxes = rows.compactMap { atlas.focus[$0.country] }
        let world = CGRect(x: 0, y: 0, width: MapAtlas.width, height: MapAtlas.height)
        camera.show(boxes.isEmpty ? world : boxes.reduce(.null) { $0.union($1) }, animated: animated)
    }

    // MARK: Panel

    private var panel: some View {
        CountryPanel(rows: rows, colors: colors, visited: visited, selection: selection, select: select, setVisited: setVisited, add: add)
    }
    /// Large text needs more of the screen from the start.
    private var panelSize: PanelSize { size ?? (textSize.isAccessibilitySize ? .tall : .half) }

    private func covered(_ screen: GeometryProxy, isWide: Bool) -> UIEdgeInsets {
        let bars = screen.safeAreaInsets
        if isWide { return UIEdgeInsets(top: bars.top, left: bars.leading + Self.sideWidth + 2 * Self.margin, bottom: bars.bottom, right: bars.trailing) }
        // Behind a tall panel the map stays where it is.
        let share = min(panelSize.rawValue, PanelSize.half.rawValue)
        return UIEdgeInsets(top: bars.top, left: bars.leading, bottom: bars.bottom + screen.size.height * share, right: bars.trailing)
    }

    private var sidePanel: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return panel
            .padding(.top, 8)
            .background(Palette.surface, in: shape)
            .clipShape(shape)
            .overlay { shape.strokeBorder(Palette.line, lineWidth: 1) }
            .frame(width: Self.sideWidth)
            .padding(Self.margin)
    }

    private func bottomPanel(_ screen: GeometryProxy) -> some View {
        let full = screen.size.height, height = min(full * PanelSize.tall.rawValue, max(full * PanelSize.low.rawValue, full * panelSize.rawValue - pull))
        let shape = UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26, style: .continuous)
        return VStack(spacing: 0) {
            handle(full: full)
            panel
        }
        .frame(height: height)
        .background { shape.fill(Palette.surface).ignoresSafeArea(edges: .bottom) }
        // Above the list, whose header would cover it.
        .overlay { shape.stroke(Palette.line, lineWidth: 1).ignoresSafeArea(edges: .bottom).allowsHitTesting(false) }
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: panelSize)
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: pull == 0)
    }

    private func handle(full: CGFloat) -> some View {
        Capsule()
            .fill(Palette.secondary.opacity(0.5))
            .frame(width: 36, height: 5)
            .frame(maxWidth: .infinity, minHeight: 28)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    .updating($pull) { value, pull, _ in pull = value.translation.height }
                    .onEnded { value in
                        let aim = panelSize.rawValue - value.predictedEndTranslation.height / full
                        size = PanelSize.allCases.min { abs($0.rawValue - aim) < abs($1.rawValue - aim) }
                    }
            )
            .onTapGesture { size = panelSize == .half ? .tall : .half }
            .accessibilityElement()
            .accessibilityLabel("Size of the list")
            .accessibilityValue(sizeName)
            .accessibilityAdjustableAction { direction in
                let sizes = PanelSize.allCases, at = sizes.firstIndex(of: panelSize) ?? 1
                size = sizes[max(0, min(sizes.count - 1, at + (direction == .increment ? 1 : -1)))]
            }
    }
    private var sizeName: Text {
        switch panelSize {
        case .low: Text("Small list")
        case .half: Text("Medium list")
        case .tall: Text("Large list")
        }
    }
}
