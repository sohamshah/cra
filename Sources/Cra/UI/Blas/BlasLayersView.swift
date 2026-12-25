import BlasKit
import CraCore
import SwiftUI

/// Everything read, as a drilled core: a layer for each week or month, the newest on top, as thick as it has pages and
/// patterned by what they were. A layer comes out of the core when it is clicked (BlasUnfold).
struct BlasLayersView: View {
    @Environment(BlasFreshness.self) private var fresh
    let navigator: BlasNavigator
    @State private var span: LayerSpan
    @State private var year: Int?
    @State private var layers: [Layer]?
    @State private var months: [Layer] = []
    @State private var picked: Date?
    @State private var unfolding = BlasUnfolding()
    @State private var loadedAt = Date.distantPast
    /// The layer the address names, until it is found and scrolled to.
    @State private var wanted: Date?
    /// It is open when the view comes, so nothing moves.
    @State private var opensWithView = false
    /// `2026-12-06` in the address is the week with that day in it, `2026-12` the month.
    init(navigator: BlasNavigator) {
        self.navigator = navigator
        let query = navigator.address.query, day = query.isEmpty ? nil : SearchQuery("since:" + query).since
        _wanted = State(initialValue: day)
        _span = State(initialValue: day == nil || query.count > 7 ? .week : .month)
    }
    @State private var width: CGFloat = 900
    private let service = BlasService.shared

    private var years: [Int] { Set((layers ?? []).map { Self.year($0.start) }).sorted(by: >) }
    private var shown: [Layer] { (layers ?? []).filter { year == nil || Self.year($0.start) == year } }
    private var most: Int { layers?.map(\.pages).max() ?? 1 }
    private var dates: CGFloat { width < 560 ? 56 : 86 }
    private var coreWidth: CGFloat { width < 560 ? BlasLook.narrowCore : BlasLook.core }

    var body: some View {
        ScrollViewReader { scroll in
            page.onChange(of: layers) {
                guard let layer = wanted.flatMap({ day in layers?.first { $0.start <= day && day < $0.end } }) else { return }
                (wanted, opensWithView, picked) = (nil, true, layer.start)
                DispatchQueue.main.async { scroll.scrollTo(layer.id, anchor: .top) }
            }
        }
        .onChange(of: picked) {
            guard wanted == nil else { return }
            // In the address, so that going back from a page opened here finds the same layer open.
            navigator.go(BlasAddress(.layers, query: picked.map { String(BlasReader.dayName($0).prefix(span == .week ? 10 : 7)) } ?? ""), replacing: true)
        }
    }

    private var page: some View {
        BlasColumn(crumbs: ["Layers"], spacing: 0, width: 1060) {
            BlasHeader(number: BlasPlace.of(.layers).number, kind: "Everything read, by time", title: "Layers", intro: "Each \(span == .week ? "week" : "month") is one layer. A thicker layer has more pages, and its pattern shows their kind.",
                       edition: range, count: layers.map { "\($0.count) \(span == .week ? "week" : "month")\($0.count == 1 ? "" : "s")" } ?? "")
            if let layers, layers.isEmpty {
                BlasEmptyPlate(label: "The first layer", title: "No layers yet", detail: "Pages you read are laid down here, week by week.")
            } else if layers != nil {
                controls.padding(.bottom, 14)
                key.padding(.bottom, 26 + BlasCore(width: coreWidth).sag)
                core
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task(id: span) { await load() }
        // The whole memory is read for it, so while it stays open it is not read again at every change.
        .task(id: fresh.revision) { if Date().timeIntervalSince(loadedAt) > 60 { await load() } }
        .task(id: picked) { await look() }
    }

    private var controls: some View {
        BlasFlow(spacing: 8) {
            BlasChoice(name: "Layer", options: [(.week, "Weeks"), (.month, "Months")], picked: $span)
            if years.count > 1 { BlasChoice(name: "Year", options: [(nil, "All")] + years.map { ($0, String($0)) }, picked: $year) }
            Button("Save as Picture…") { BlasPoster.save(months) }.buttonStyle(BlasButton()).disabled(months.isEmpty)
        }
    }

    private var key: some View {
        BlasFlow(spacing: 16) {
            ForEach(BlasRock.allCases, id: \.self) { rock in
                HStack(spacing: 7) { BlasRockSample(rock: rock); BlasFacts(rock.name) }
            }
            HStack(spacing: 6) { BlasFossilShape().fill(.blas(.ink)).frame(width: 13, height: 13); BlasFacts("Saved or starred") }
        }
    }

    private var core: some View {
        // Read here and not in the rows: those are made late, and SwiftUI would not see that this view needs them.
        let shown = shown, picked = picked
        unfolding.lay(shown.enumerated().map { index, layer in (layer.start, height(layer), index + 1 < shown.count && layer.gap > 0 ? Self.gap : 0) })
        return LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, layer in
                let next = index + 1 < shown.count ? shown[index + 1] : nil, isWhole = layer.gap == 0
                let under = next.map { isWhole ? BlasCoreDrawing.seed($0.start) : BlasCoreDrawing.seed(layer.start) &+ 1 } ?? 1
                VStack(alignment: .leading, spacing: 0) {
                    BlasLayerRow(layer: layer, span: span, height: height(layer), dates: dates, coreWidth: coreWidth, room: room, under: under,
                                 own: unfolding.layer(layer.start), over: index > 0 && shown[index - 1].gap == 0 ? unfolding.layer(shown[index - 1].start) : nil,
                                 below: isWhole ? next.map { unfolding.layer($0.start) } : nil, isFirst: index == 0, isLast: next == nil,
                                 showsYear: index == 0 || Self.year(shown[index - 1].start) != Self.year(layer.start), isOpen: picked == layer.start,
                                 toggle: { self.picked = self.picked == layer.start ? nil : layer.start }, open: { navigator.go($0) },
                                 measured: { [unfolding] in unfolding.measured(layer.start, $0) })
                    if next != nil, !isWhole {
                        BlasFacts("\(layer.gap) \(span == .week ? "week" : "month")\(layer.gap == 1 ? "" : "s") without pages")
                            .frame(maxWidth: .infinity, minHeight: Self.gap, alignment: .leading).padding(.leading, dates + coreWidth + 22)
                            .background(alignment: .topLeading) { BlasCoreGap(above: under, width: coreWidth, isOut: unfolding.layer(layer.start).isOut).padding(.leading, dates) }
                    }
                }
                // What is over a layer hides its face until it has come out.
                .zIndex(Double(-index)).id(layer.id)
            }
        }
        .background { BlasUnfoldGround(unfolding: unfolding) }
        .onReceive(NotificationCenter.default.publisher(for: BlasUnfolding.pressed)) { note in if let day = note.object as? Date { self.picked = self.picked == day ? nil : day } }
        .padding(.bottom, 40)
    }
    private static let gap: CGFloat = 46
    /// For the words beside the core.
    private var room: CGFloat { min(width, 1060) - dates - coreWidth }

    private func height(_ layer: Layer) -> CGFloat {
        BlasLook.layer.lowerBound + (BlasLook.layer.upperBound - BlasLook.layer.lowerBound) * pow(CGFloat(layer.pages) / CGFloat(max(1, most)), 0.8)
    }
    private var range: String {
        guard let first = layers?.last?.start, let last = layers?.first?.start else { return "" }
        let (from, to) = (first.formatted(.dateTime.month(.wide).year()), last.formatted(.dateTime.month(.wide).year()))
        return from == to ? from : "\(from) to \(to)"
    }
    static func year(_ date: Date) -> Int { Calendar.current.component(.year, from: date) }

    private func load() async {
        guard let reader = service.reader, let found = try? await reader.layers(by: span), !Task.isCancelled else { return }
        if let picked, !found.contains(where: { $0.start == picked }) { self.picked = nil }
        layers = found
        loadedAt = Date()
        if picked != nil { await look() }
        if let year, !years.contains(year) { self.year = nil }
        // The picture has a layer a month, whatever is shown.
        if span == .month { months = found } else if let made = try? await reader.layers(by: .month) { months = made }
    }
    private func look() async {
        guard let picked, let layer = layers?.first(where: { $0.start == picked }) else { return unfolding.close() }
        let isThere = opensWithView
        unfolding.press(picked, isThere: isThere)
        guard let contents = try? await service.reader?.contents(from: layer.start, to: layer.end), !Task.isCancelled else { return }
        unfolding.fill(picked, contents, isThere: isThere)
        opensWithView = false
    }
}

private struct BlasLayerRow: View {
    let layer: Layer
    let span: LayerSpan
    let height: CGFloat
    let dates: CGFloat, coreWidth: CGFloat, room: CGFloat
    let under: UInt64
    /// Its own opening, and those of the layers it touches: where one of them comes out, this one's end is bare.
    let own: BlasUnfold
    let over: BlasUnfold?, below: BlasUnfold?
    let isFirst: Bool, isLast: Bool, showsYear: Bool, isOpen: Bool
    var toggle: () -> Void
    var open: (BlasAddress) -> Void
    var measured: (CGFloat) -> Void
    @State private var hovered = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Button(action: toggle) {
                HStack(alignment: .top, spacing: 0) {
                    date.modifier(BlasStays(layer: own, gap: 0, height: 60)).frame(width: lead, alignment: .leading)
                    ZStack(alignment: .topLeading) {
                        words(names, lines: height > 70 ? 2 : 1).modifier(BlasTurned(layer: own, whenOpen: false))
                        // Open, its names are listed below, so it says which one it is.
                        if own.isOut { words(Self.name(layer, span), lines: 1).modifier(BlasTurned(layer: own, whenOpen: true)) }
                    }
                    Spacer(minLength: 0)
                }
                .multilineTextAlignment(.leading)
                .padding(.top, 9).frame(maxWidth: .infinity, minHeight: own.isOut ? BlasUnfolding.head : height, alignment: .topLeading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            .accessibilityLabel("\(Self.name(layer, span)), \(facts). \(names)")
            .accessibilityHint(isOpen ? "Closes the layer" : "Opens the layer")
            .accessibilityAddTraits(isOpen ? .isSelected : [])
            if let contents = own.contents { inside(contents).padding(.leading, lead).padding(.top, BlasUnfolding.head + 6).padding(.bottom, 34) }
        }
        .modifier(BlasUnfoldingHeight(layer: own, closed: height, measured: measured))
        .background(alignment: .topLeading) { piece.padding(.leading, dates) }
        // From the core's edge to its words, as in a log of a drilling.
        .overlay(alignment: .topLeading) { BlasRule().padding(.leading, dates + coreWidth) }
    }

    private func words(_ title: String, lines: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: BlasLook.Size.lead, weight: .semibold)).lineLimit(lines).underline(hovered, color: .blas(.controlLine))
            BlasFacts(facts).lineLimit(1)
        }
    }

    /// In its place, or out of the core with both its faces to be seen, and the rest of the core on dashed lines.
    private var piece: some View {
        let core = BlasCore(width: coreWidth), gap = isFirst ? 0 : BlasUnfolding.gap(core)
        return ZStack(alignment: .topLeading) {
            if own.isOut { BlasCoreGuides(width: coreWidth) }
            ZStack {
                BlasCorePiece(layer: layer, under: under, width: coreWidth, isFirst: isFirst || own.isOut || over?.isOut == true, isLast: isLast || own.isOut || below?.isOut == true)
                if own.isOut {
                    BlasCorePiece(layer: layer, under: under, width: coreWidth, isFirst: true, isLast: true, picked: true).modifier(BlasClayed(layer: own))
                    Color.clear.contentShape(Rectangle()).onTapGesture(perform: toggle).help("Put this layer back")
                }
            }
            .frame(width: coreWidth, height: height)
            // Loose under the pointer.
            .offset(x: hovered && !own.isOut && !ReduceMotion.isOn ? 4 : 0).animation(.easeOut(duration: Design.Motion.hover), value: hovered)
            .modifier(BlasStays(layer: own, gap: gap, height: height))
        }
    }

    private var date: some View {
        VStack(alignment: .leading, spacing: 2) {
            if showsYear { Text(layer.start.formatted(.dateTime.year())).font(BlasType.slip(BlasLook.Size.field)) }
            BlasLabel(span == .week ? layer.start.formatted(.dateTime.day().month(.abbreviated)) : layer.start.formatted(.dateTime.month(dates < 80 ? .abbreviated : .wide)), tone: isOpen ? .accent : hovered ? .ink : .muted)
        }
    }
    /// Where they begin.
    private var lead: CGFloat { dates + coreWidth + (coreWidth < BlasLook.core ? 12 : 22) }
    static func name(_ layer: Layer, _ span: LayerSpan) -> String {
        span == .week ? "Week of \(layer.start.formatted(date: .long, time: .omitted))" : layer.start.formatted(.dateTime.month(.wide).year())
    }
    private var names: String { layer.names.isEmpty ? "No names found" : layer.names.map(\.name).joined(separator: ", ") }
    private var facts: String {
        "\(layer.pages.formatted()) page\(layer.pages == 1 ? "" : "s")" + (layer.saved > 0 ? " · \(layer.saved) saved" : "")
    }

    @ViewBuilder private func inside(_ contents: LayerContents) -> some View {
        // The pages beside the rest where there is room, so that the core has less far to go.
        let isWide = room - 22 >= BlasLook.pair, hasMore = !contents.searches.isEmpty || contents.hosts.count > 1
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 14) {
                BlasFlow(spacing: 14) {
                    ForEach(layer.beds, id: \.kind) { bed in
                        if let rock = BlasRock(rawValue: bed.kind.rawValue) { HStack(spacing: 7) { BlasRockSample(rock: rock); BlasFacts("\(rock.name) \(bed.pages.formatted())") } }
                    }
                }
                if !layer.names.isEmpty { BlasFlow { ForEach(layer.names) { name in BlasChip(entity: name) { open(BlasAddress(.name, id: name.id)) } } } }
            }.modifier(BlasUncovered(layer: own, turn: 0))
            if !contents.notes.isEmpty {
                BlasSection(title: "Saved") { ForEach(contents.notes, id: \.note.id) { item in BlasNoteText(note: item.note) } }.modifier(BlasUncovered(layer: own, turn: 1))
            }
            if isWide, hasMore {
                HStack(alignment: .top, spacing: 30) { most(contents); more(contents).frame(width: BlasLook.pair * 0.42) }
            } else { most(contents); more(contents) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func most(_ contents: LayerContents) -> some View {
        BlasSection(title: "Read most") { BlasRows(contents.pages) { page in BlasPageRow(page: page, dense: true, show: { open(BlasAddress(.page, id: page.id)) }) } }.modifier(BlasUncovered(layer: own, turn: 1))
    }
    private func more(_ contents: LayerContents) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            if !contents.searches.isEmpty {
                BlasSection(title: "Searched for") { BlasFlow { ForEach(contents.searches, id: \.self) { query in Button { open(BlasAddress(.search, query: query)) } label: { Text(query).lineLimit(1) }.buttonStyle(BlasChipStyle()) } } }.modifier(BlasUncovered(layer: own, turn: 2))
            }
            if contents.hosts.count > 1 {
                BlasSection(title: "Sites") { BlasFlow { ForEach(contents.hosts, id: \.host) { site in
                    Button { open(BlasAddress(.search, query: "site:\(site.host) \(dated)")) } label: { HStack(spacing: 6) { Text(site.host).lineLimit(1); BlasFacts("\(site.pages)") } }.buttonStyle(BlasChipStyle())
                } } }.modifier(BlasUncovered(layer: own, turn: 3))
            }
            Button(span == .week ? "Search This Week" : "Search This Month") { open(BlasAddress(.search, query: dated + " ")) }.buttonStyle(BlasButton()).modifier(BlasUncovered(layer: own, turn: 4))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private var dated: String { "since:\(BlasReader.dayName(layer.start)) before:\(BlasReader.dayName(layer.end))" }
}
