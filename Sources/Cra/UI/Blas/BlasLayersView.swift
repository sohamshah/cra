import AppKit
import BlasKit
import CraCore
import SwiftUI
import UniformTypeIdentifiers

/// Everything read, as a drilled core: a layer for each week or month, the newest on top, as thick as it has pages and
/// patterned by what they were. A layer opens where it lies.
struct BlasLayersView: View {
    @Environment(BlasFreshness.self) private var fresh
    let navigator: BlasNavigator
    @State private var span: LayerSpan
    @State private var year: Int?
    @State private var layers: [Layer]?
    @State private var months: [Layer] = []
    @State private var picked: Date?
    @State private var contents: LayerContents?
    @State private var loadedAt = Date.distantPast
    /// The layer the address names, until it is found and scrolled to.
    @State private var wanted: Date?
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
                (wanted, picked) = (nil, layer.start)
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
        let (shown, picked, contents) = (shown, picked, contents)
        return LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, layer in
                let next = index + 1 < shown.count ? shown[index + 1] : nil
                let under = next.map { layer.gap > 0 ? BlasCoreDrawing.seed(layer.start) &+ 1 : BlasCoreDrawing.seed($0.start) } ?? 1
                BlasLayerRow(layer: layer, span: span, height: height(layer), dates: dates, coreWidth: coreWidth, under: under, isFirst: index == 0, isLast: next == nil,
                             showsYear: index == 0 || Self.year(shown[index - 1].start) != Self.year(layer.start), isOpen: picked == layer.start,
                             contents: picked == layer.start ? contents : nil, toggle: { self.picked = picked == layer.start ? nil : layer.start }, open: { navigator.go($0) }).id(layer.id)
                if next != nil, layer.gap > 0 {
                    BlasFacts("\(layer.gap) \(span == .week ? "week" : "month")\(layer.gap == 1 ? "" : "s") without pages")
                        .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading).padding(.leading, dates + coreWidth + 22)
                        .background(alignment: .topLeading) { BlasCoreGap(above: under, width: coreWidth).padding(.leading, dates) }
                }
            }
        }.padding(.bottom, 40)
    }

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
        if let year, !years.contains(year) { self.year = nil }
        // The picture has a layer a month, whatever is shown.
        if span == .month { months = found } else if let made = try? await reader.layers(by: .month) { months = made }
    }
    private func look() async {
        contents = nil
        guard let layer = layers?.first(where: { $0.start == picked }) else { return }
        contents = try? await service.reader?.contents(from: layer.start, to: layer.end)
    }
}

private struct BlasLayerRow: View {
    let layer: Layer
    let span: LayerSpan
    let height: CGFloat
    let dates: CGFloat, coreWidth: CGFloat
    let under: UInt64
    let isFirst: Bool, isLast: Bool, showsYear: Bool, isOpen: Bool
    let contents: LayerContents?
    var toggle: () -> Void
    var open: (BlasAddress) -> Void
    @State private var hovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(alignment: .top, spacing: 0) {
                    date.frame(width: words, alignment: .leading)
                    VStack(alignment: .leading, spacing: 4) {
                        // Open, its names are listed below, so it says which one it is.
                        Text(isOpen ? Self.name(layer, span) : names).font(.system(size: BlasLook.Size.lead, weight: .semibold)).lineLimit(height > 70 && !isOpen ? 2 : 1).underline(hovered, color: .blas(.controlLine))
                        BlasFacts(facts).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .multilineTextAlignment(.leading)
                .padding(.top, 9).frame(maxWidth: .infinity, minHeight: isOpen ? 0 : height, alignment: .topLeading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            .accessibilityLabel("\(Self.name(layer, span)), \(facts). \(names)")
            .accessibilityHint(isOpen ? "Closes the layer" : "Opens the layer")
            .accessibilityAddTraits(isOpen ? .isSelected : [])
            if isOpen { inside.padding(.leading, words).padding(.top, 12).padding(.bottom, 26) }
        }
        .frame(minHeight: height, alignment: .topLeading)
        .background(alignment: .topLeading) {
            BlasCorePiece(layer: layer, under: under, width: coreWidth, isFirst: isFirst, isLast: isLast, picked: isOpen).padding(.leading, dates)
        }
        // From the core's edge to its words, as in a log of a drilling.
        .overlay(alignment: .topLeading) { BlasRule().padding(.leading, dates + coreWidth) }
    }

    private var date: some View {
        VStack(alignment: .leading, spacing: 2) {
            if showsYear { Text(layer.start.formatted(.dateTime.year())).font(BlasType.slip(BlasLook.Size.field)) }
            BlasLabel(span == .week ? layer.start.formatted(.dateTime.day().month(.abbreviated)) : layer.start.formatted(.dateTime.month(dates < 80 ? .abbreviated : .wide)), tone: isOpen ? .accent : hovered ? .ink : .muted)
        }
    }
    /// Where they begin.
    private var words: CGFloat { dates + coreWidth + (coreWidth < BlasLook.core ? 12 : 22) }
    static func name(_ layer: Layer, _ span: LayerSpan) -> String {
        span == .week ? "Week of \(layer.start.formatted(date: .long, time: .omitted))" : layer.start.formatted(.dateTime.month(.wide).year())
    }
    private var names: String { layer.names.isEmpty ? "No names found" : layer.names.map(\.name).joined(separator: ", ") }
    private var facts: String {
        "\(layer.pages.formatted()) page\(layer.pages == 1 ? "" : "s")" + (layer.saved > 0 ? " · \(layer.saved) saved" : "")
    }

    @ViewBuilder private var inside: some View {
        VStack(alignment: .leading, spacing: 20) {
            BlasFlow(spacing: 14) {
                ForEach(layer.beds, id: \.kind) { bed in
                    if let rock = BlasRock(rawValue: bed.kind.rawValue) { HStack(spacing: 7) { BlasRockSample(rock: rock); BlasFacts("\(rock.name) \(bed.pages.formatted())") } }
                }
            }
            if !layer.names.isEmpty { BlasFlow { ForEach(layer.names) { name in BlasChip(entity: name) { open(BlasAddress(.name, id: name.id)) } } } }
            if let contents {
                if !contents.notes.isEmpty {
                    BlasSection(title: "Saved") {
                        ForEach(contents.notes, id: \.note.id) { item in BlasNoteText(note: item.note) }
                    }
                }
                BlasSection(title: "Read most") { BlasRows(contents.pages) { page in BlasPageRow(page: page, dense: true, show: { open(BlasAddress(.page, id: page.id)) }) } }
                if !contents.searches.isEmpty {
                    BlasSection(title: "Searched for") { BlasFlow { ForEach(contents.searches, id: \.self) { query in Button { open(BlasAddress(.search, query: query)) } label: { Text(query).lineLimit(1) }.buttonStyle(BlasChipStyle()) } } }
                }
                if contents.hosts.count > 1 {
                    BlasSection(title: "Sites") { BlasFlow { ForEach(contents.hosts, id: \.host) { site in
                        Button { open(BlasAddress(.search, query: "site:\(site.host) \(dated)")) } label: { HStack(spacing: 6) { Text(site.host).lineLimit(1); BlasFacts("\(site.pages)") } }.buttonStyle(BlasChipStyle())
                    } } }
                }
                Button(span == .week ? "Search This Week" : "Search This Month") { open(BlasAddress(.search, query: dated + " ")) }.buttonStyle(BlasButton())
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private var dated: String { "since:\(BlasReader.dayName(layer.start)) before:\(BlasReader.dayName(layer.end))" }
}

/// All the layers on one sheet, to keep or to print: a layer for each month.
struct BlasPoster: View {
    let layers: [Layer]
    let showsNames: Bool
    static let size = CGSize(width: 1200, height: 1800)
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                BlasDrawing(art: BlasPicture.lockup, tone: .ink).frame(width: 210)
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    Text(range).font(BlasType.slip(BlasLook.Size.posterText))
                    Text("\(layers.count) months").font(BlasType.slip(BlasLook.Size.posterText)).foregroundStyle(.blas(.muted))
                }
            }
            Text("Layers").font(BlasType.slip(BlasLook.Size.poster)).padding(.top, 46)
            Text("\(layers.reduce(0) { $0 + $1.new }.formatted()) pages").font(BlasType.slip(BlasLook.Size.day)).foregroundStyle(.blas(.muted)).padding(.top, 2)
            drawing.padding(.top, 34)
            BlasRule().padding(.top, 26)
            HStack(spacing: 0) {
                ForEach(BlasRock.allCases, id: \.self) { rock in
                    HStack(spacing: 11) { BlasRockSample(rock: rock, size: CGSize(width: 46, height: 28)); Text(rock.name).font(BlasType.slip(BlasLook.Size.intro)).fixedSize() }
                    if rock != BlasRock.allCases.last { Spacer(minLength: 0) }
                }
            }.padding(.top, 22)
        }
        .padding(76)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .foregroundStyle(.blas(.ink)).background(.blas(.canvas))
        .overlay { Rectangle().strokeBorder(.blas(.rule), lineWidth: 1).padding(30) }
    }

    private var range: String {
        guard let first = layers.last?.start, let last = layers.first?.start else { return "" }
        return "\(first.formatted(.dateTime.month(.wide).year())) to \(last.formatted(.dateTime.month(.wide).year()))"
    }

    private var drawing: some View {
        Canvas { context, size in
            let core = BlasCore(width: 440), top = core.sag + 4, room = size.height - top - core.sag - 8, left: CGFloat = 128
            // As thick as they have pages, and none too thin for its month.
            let least = min(30, room / CGFloat(max(1, layers.count)) * 0.6), parts = layers.map { pow(CGFloat($0.pages), 0.8) }, sum = max(1, parts.reduce(0, +))
            var y = top, inside = context
            inside.translateBy(x: left, y: 0)
            for (index, layer) in layers.enumerated() {
                let height = least + (room - least * CGFloat(layers.count)) * parts[index] / sum
                let under = index + 1 < layers.count ? BlasCoreDrawing.seed(layers[index + 1].start) : 1
                BlasCoreDrawing.draw(layer, core: core, top: y, height: height, under: under, isFirst: index == 0, picked: false, dark: scheme == .dark, in: inside)
                if index == 0 { BlasCoreDrawing.face(core, at: y, in: inside) }
                if index == layers.count - 1 { BlasCoreDrawing.floor(core, at: y + height, under: under, in: inside) }
                var leader = Path()
                leader.move(to: CGPoint(x: left + core.width, y: y)); leader.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(leader, with: .color(.blas(.rule)), lineWidth: 1)
                let isNewYear = index == 0 || BlasLayersView.year(layers[index - 1].start) != BlasLayersView.year(layer.start)
                context.draw(Self.text(layer.start.formatted(.dateTime.month(.abbreviated)), BlasType.slip(BlasLook.Size.intro), .muted), at: CGPoint(x: left - 18, y: y + 5), anchor: .topTrailing)
                if isNewYear { context.draw(Self.text(layer.start.formatted(.dateTime.year()), BlasType.slip(BlasLook.Size.posterText), .ink), at: CGPoint(x: 0, y: y + 2), anchor: .topLeading) }
                let column = left + core.width + 26
                context.draw(Self.text(layer.pages.formatted(), .system(size: BlasLook.Size.intro).monospacedDigit(), .muted), at: CGPoint(x: size.width, y: y + 6), anchor: .topTrailing)
                if showsNames, height >= 27 {
                    context.draw(Self.text(Self.fitted(layer.names.map(\.name), to: size.width - column - 70), .system(size: BlasLook.Size.intro), .ink), at: CGPoint(x: column, y: y + 6), anchor: .topLeading)
                }
                y += height
            }
        }
        .frame(maxHeight: .infinity)
    }

    private static func text(_ words: String, _ font: Font, _ tone: BlasLook.Tone) -> Text { Text(words).font(font).foregroundColor(.blas(tone)) }

    /// As many whole names as there is room for on one line.
    private static func fitted(_ names: [String], to width: CGFloat) -> String {
        let font = NSFont.systemFont(ofSize: BlasLook.Size.intro)
        var line = ""
        for name in names {
            let longer = line.isEmpty ? name : line + ", " + name
            if (longer as NSString).size(withAttributes: [.font: font]).width > width { continue }
            line = longer
        }
        return line
    }

    @MainActor static func png(_ layers: [Layer], names: Bool, dark: Bool) -> Data? {
        let renderer = ImageRenderer(content: BlasPoster(layers: layers, showsNames: names).environment(\.colorScheme, dark ? .dark : .light))
        renderer.scale = 2
        return renderer.cgImage.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }

    @MainActor static func save(_ layers: [Layer]) {
        let names = NSButton(checkboxWithTitle: "Include names", target: nil, action: nil), dark = NSButton(checkboxWithTitle: "Dark", target: nil, action: nil)
        names.state = .on
        dark.state = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .on : .off
        let row = NSStackView(views: [names, dark])
        row.spacing = 18
        row.edgeInsets = NSEdgeInsets(top: 12, left: 20, bottom: 12, right: 20)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Layers \(BlasReader.dayName(Date())).png"
        panel.allowedContentTypes = [.png]
        panel.accessoryView = row
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try png(layers, names: names.state == .on, dark: dark.state == .on)?.write(to: url) } catch { BlasService.shared.app?.main?.showToast("The picture can't be saved") }
    }
}
