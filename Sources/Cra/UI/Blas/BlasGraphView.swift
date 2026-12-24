import CraCore
import BlasKit
import SwiftUI

/// The graph as a plate: a sign and a printed name for each thing, a line where two belong together, a broken one where a
/// link was followed. What is picked is in clay, and the slip beside the plate says what it is and what it leads to.
struct BlasGraphView: View {
    @Environment(BlasFreshness.self) private var fresh
    let entity: Int64?
    var open: (BlasAddress) -> Void
    @State private var graph = GraphData()
    @State private var layout = GraphLayout(GraphData())
    @State private var picked: Int64?
    @State private var span = 0
    @State private var asList = false
    @State private var loaded = false
    private let service = BlasService.shared

    private static let spans = [(value: 0, title: "All"), (value: 365, title: "Year"), (value: 30, title: "Month"), (value: 7, title: "Week")]
    private var centre: GraphNode? { entity.flatMap { id in graph.nodes.first { $0.id == id } } }

    var body: some View {
        GeometryReader { space in
            let isWide = space.size.width >= BlasLook.wide, isEmpty = loaded && graph.nodes.isEmpty
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    BlasCrumbs(parts: ["Graph"] + (centre.map { [$0.name] } ?? []))
                    BlasHeader(number: "04", kind: "Reading atlas", title: centre?.name ?? "Reading trails", intro: "Follow the links between the things you read.",
                               edition: entity == nil ? spanName : "Around one name", count: graph.nodes.isEmpty ? "" : "\(graph.nodes.count) entries · \(graph.edges.count) connections")
                    if isEmpty {
                        BlasEmptyPlate(label: "The first entry", title: "No connections recorded yet",
                                       detail: "Names on the pages you read are joined here once two pages share them.", action: span == 0 ? nil : ("Show All", { span = 0 }))
                        spanChips.padding(.top, 14)
                    } else if isWide {
                        HStack(spacing: 0) { plate; inspector.frame(width: 268) }.frame(maxHeight: .infinity)
                    } else {
                        plate.frame(minHeight: 380)
                        inspector.frame(height: 250).padding(.top, -1)
                    }
                }
                .padding(.horizontal, 32).padding(.bottom, 28)
                .frame(maxWidth: 1570).frame(maxWidth: .infinity)
                .frame(minHeight: isEmpty ? nil : isWide ? max(space.size.height, 640) : max(space.size.height, 860),
                       maxHeight: isWide && !isEmpty ? max(space.size.height, 640) : nil, alignment: .top)
            }
        }
        .task(id: "\(entity ?? 0) \(span)") { await load(keeping: false) }
        .onChange(of: fresh.revision) { Task { await load(keeping: true) } }
    }

    private var spanName: String { switch span { case 365: "The last year"; case 30: "The last month"; case 7: "The last week"; default: "All time" } }

    private var spanChips: some View { BlasChoice(name: "Time", options: Self.spans, picked: $span) }

    private var plate: some View {
        BlasPlate {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { BlasLabel("Fig. 01", tone: .ink); BlasLabel("/"); BlasLabel(centre?.name ?? "Names read about most") }.lineLimit(1).fixedSize()
                BlasLabel("Fig. 01", tone: .ink)
            }
            Spacer(minLength: 0)
            if entity == nil { spanChips } else { Button { open(BlasAddress(.graph)) } label: { Text("Whole Graph").font(BlasType.mono(BlasLook.Size.label, .medium)) }.buttonStyle(BlasChipStyle()) }
            Button { asList.toggle() } label: { Text("List").font(BlasType.mono(BlasLook.Size.label, .medium)).lineLimit(1).fixedSize() }.buttonStyle(BlasChipStyle(on: asList))
                .help(asList ? "Show the graph" : "Read the graph as a list").accessibilityAddTraits(asList ? .isSelected : [])
        } content: {
            if asList { BlasGraphList(graph: graph, picked: picked) { picked = $0 } } else {
                ZStack {
                    BlasDrawing(art: BlasPicture.atlas, tone: .engraving, covers: true).opacity(BlasLook.Ink.engraving)
                    BlasPlateFrame()
                    BlasPlot(graph: graph, layout: $layout, picked: picked) { node in
                        if picked == node.id { go(node) } else { picked = node.id }
                    }
                }.clipped()
            }
            BlasRule()
            key
        }
    }

    /// What the signs and the lines are.
    private var key: some View {
        let shapes = BlasShape.allCases.filter { shape in graph.nodes.contains { BlasShape($0.kind) == shape } }
        return BlasFlow(spacing: 14) {
            ForEach(shapes, id: \.self) { shape in
                HStack(spacing: 4) { BlasGlyph(shape: shape, size: BlasLook.Size.smallGlyph); Text(shape.rawValue.capitalized) }
            }
            HStack(spacing: 6) { line(dashed: false); Text("Related") }
            if graph.edges.contains(where: \.isTrail) { HStack(spacing: 6) { line(dashed: true); Text("Visit trail") } }
        }
        .font(BlasType.mono(BlasLook.Size.mark, .medium)).foregroundStyle(.blas(.muted)).lineLimit(1)
        .padding(.horizontal, 15).padding(.vertical, 11)
    }
    private func line(dashed: Bool) -> some View {
        Path { $0.move(to: CGPoint(x: 0, y: 1)); $0.addLine(to: CGPoint(x: 17, y: 1)) }
            .stroke(.blas(.graphLine), style: .init(lineWidth: 1, dash: dashed ? [3.2, 3.2] : [])).frame(width: 17, height: 2).accessibilityHidden(true)
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                BlasLabel("Selected entry")
                Spacer()
                if let place = graph.nodes.firstIndex(where: { $0.id == picked }) { BlasLabel(String(format: "%02d / %02d", place + 1, graph.nodes.count)) }
            }.lineLimit(1).padding(.horizontal, 15).frame(height: 40)
            BlasRule()
            if let node = graph.nodes.first(where: { $0.id == picked }) {
                BlasGraphEntry(node: node, graph: graph, isCentre: node.id == entity, pick: { picked = $0 }, open: open).id(node.id)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(.blas(.paper))
        .overlay { Rectangle().strokeBorder(.blas(.rule), lineWidth: 1) }
        .padding(.leading, -1)
    }

    private func go(_ node: GraphNode) {
        if let page = node.pageID { open(BlasAddress(.page, id: page)) } else { open(BlasAddress(node.id == entity ? .name : .graph, id: node.id)) }
    }

    private func load(keeping: Bool) async {
        guard let reader = service.reader else { return }
        let since = span == 0 ? nil : Date().addingTimeInterval(-Double(span) * 86400)
        guard let made = try? await (entity != nil ? reader.around(entity: entity!) : reader.overview(since: since)) else { return }
        loaded = true
        guard made != graph else { return }
        let old = keeping ? Dictionary(uniqueKeysWithValues: zip(graph.nodes.map(\.id), layout.points)) : [:]
        var next = GraphLayout(made, keeping: old)
        // Most of the way before it is shown, so it doesn't burst open.
        if keeping { next.warm(0.15) } else { next.settle(220) }
        // Something is always picked, so the slip beside the plate has something to say.
        if !made.nodes.contains(where: { $0.id == picked }) { picked = entity ?? made.nodes.max { $0.weight < $1.weight }?.id }
        graph = made
        layout = next
    }
}

/// The picked entry: what it is, what is known of it, and what it leads to.
private struct BlasGraphEntry: View {
    let node: GraphNode
    let graph: GraphData
    let isCentre: Bool
    var pick: (Int64) -> Void
    var open: (BlasAddress) -> Void
    @State private var about = ""
    @State private var address = ""

    /// Each neighbour once: a relation a page states says more than a trail, and a trail more than that they belong together.
    private var links: [(node: GraphNode, how: String)] {
        var found: [Int64: (rank: Int, how: String, weight: Double)] = [:]
        for edge in graph.edges where edge.a == node.id || edge.b == node.id {
            let other = edge.a == node.id ? edge.b : edge.a
            let new = edge.relation.map { (2, $0, edge.weight) } ?? (edge.isTrail ? (1, edge.a == node.id ? "Led to" : "Came from", edge.weight) : (0, "Related", edge.weight))
            if (found[other]?.rank ?? -1) < new.0 { found[other] = new }
        }
        let nodes = Dictionary(uniqueKeysWithValues: graph.nodes.map { ($0.id, $0) })
        return found.sorted { ($0.value.rank, $0.value.weight, $1.key) > ($1.value.rank, $1.value.weight, $0.key) }.compactMap { link in nodes[link.key].map { ($0, link.value.how) } }
    }

    var body: some View {
        let links = links
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 7) { BlasGlyph(shape: BlasShape(node.kind), picked: true); BlasLabel(BlasText.one(node.kind), tone: .accent) }
                Text(node.name).blasDisplay(BlasLook.Size.entry).lineLimit(5).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).padding(.top, 8)
                if !about.isEmpty { Text(about).font(.system(size: BlasLook.Size.body)).foregroundStyle(.blas(.muted)).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 9) }
                BlasFlow(spacing: 8) {
                    if let page = node.pageID {
                        Button("Open Page") { BlasService.shared.open(page: address) }.disabled(address.isEmpty)
                        Button("Details") { open(BlasAddress(.page, id: page)) }
                    } else {
                        Button("Pages") { open(BlasAddress(.name, id: node.id)) }
                        if !isCentre { Button("Show Around It") { open(BlasAddress(.graph, id: node.id)) } }
                    }
                }.buttonStyle(BlasButton()).padding(.top, 15)
                BlasLabel("\(links.count) connection\(links.count == 1 ? "" : "s")").padding(.top, 24).padding(.bottom, 8)
                ForEach(links, id: \.node.id) { link in
                    BlasRule()
                    Button { pick(link.node.id) } label: {
                        HStack(spacing: 8) {
                            BlasGlyph(shape: BlasShape(link.node.kind), size: BlasLook.Size.smallGlyph)
                            Text(link.node.name).font(.system(size: BlasLook.Size.body)).lineLimit(2).multilineTextAlignment(.leading)
                            Spacer(minLength: 4)
                            // A relation in a page's own words can be long; the name goes first.
                            BlasLabel(link.how.count > 14 ? link.how.prefix(13) + "…" : link.how).lineLimit(1).fixedSize()
                        }.padding(.vertical, 8).frame(minHeight: 38).contentShape(Rectangle())
                    }.buttonStyle(BlasRowButton())
                }
            }.padding(.horizontal, 17).padding(.vertical, 19)
        }
        .task {
            guard let reader = BlasService.shared.reader else { return }
            if let id = node.pageID, let page = (try? await reader.page(id)) ?? nil {
                address = page.address
                about = (page.summary.isEmpty ? page.about : page.summary).isEmpty ? BlasText.meta(page) : page.summary.isEmpty ? page.about : page.summary
            } else if let entity = (try? await reader.entity(node.id)) ?? nil {
                about = entity.about.isEmpty ? "On \(entity.pages) page\(entity.pages == 1 ? "" : "s") you visited." : entity.about
            }
        }
    }
}

/// The same graph in words, for who can't use the plate or would rather read it.
private struct BlasGraphList: View {
    let graph: GraphData
    let picked: Int64?
    var pick: (Int64) -> Void
    var body: some View {
        let names = Dictionary(uniqueKeysWithValues: graph.nodes.map { ($0.id, $0.name) })
        ScrollView {
            HStack(alignment: .top, spacing: 24) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    BlasLabel("Entries").padding(.bottom, 8)
                    ForEach(graph.nodes) { node in
                        BlasRule()
                        Button { pick(node.id) } label: {
                            HStack(spacing: 8) {
                                BlasGlyph(shape: BlasShape(node.kind), size: BlasLook.Size.smallGlyph, picked: node.id == picked)
                                Text(node.name).lineLimit(1).fontWeight(node.id == picked ? .semibold : .regular).foregroundStyle(node.id == picked ? .blas(.accent) : .blas(.ink))
                                Spacer(minLength: 4)
                                BlasLabel(BlasText.one(node.kind))
                            }.frame(height: 34).contentShape(Rectangle())
                        }.buttonStyle(BlasRowButton()).accessibilityAddTraits(node.id == picked ? .isSelected : [])
                    }
                }
                LazyVStack(alignment: .leading, spacing: 0) {
                    BlasLabel("Connections").padding(.bottom, 8)
                    ForEach(graph.edges, id: \.self) { edge in
                        BlasRule()
                        Text(edge.isTrail ? "Visited from \(names[edge.a] ?? "") to \(names[edge.b] ?? "")" : "\(names[edge.a] ?? "") \(edge.relation ?? "and") \(names[edge.b] ?? "")")
                            .lineLimit(2).padding(.vertical, 8).frame(minHeight: 34, alignment: .leading)
                    }
                }
            }.font(.system(size: BlasLook.Size.body)).padding(16)
        }.frame(maxHeight: .infinity)
    }
}

/// The plot itself: pan it, zoom it, drag an entry, click one to pick it.
private struct BlasPlot: View {
    let graph: GraphData
    @Binding var layout: GraphLayout
    let picked: Int64?
    var click: (GraphNode) -> Void
    @State private var pan = CGSize.zero
    @State private var panStart: CGSize?
    @State private var zoom = 1.0
    @State private var zoomStart: Double?
    /// The view is as `fit` left it: nobody has moved it or zoomed since.
    @State private var isFitted = true
    @State private var hovered: Int?
    @State private var area = CGSize(width: 700, height: 460)

    var body: some View {
        GeometryReader { space in
            TimelineView(.animation(minimumInterval: 1 / 60, paused: layout.isSettled)) { timeline in
                Canvas { context, size in draw(context, size) }
                    .onChange(of: timeline.date) { if !layout.isSettled { layout.step() } }
            }
            .contentShape(Rectangle())
            .gesture(drag(space.size))
            .gesture(MagnifyGesture().onChanged { value in zoomStart = zoomStart ?? zoom; zoom = min(4, max(0.25, (zoomStart ?? 1) * value.magnification)); isFitted = false }.onEnded { _ in zoomStart = nil })
            .onContinuousHover { phase in if case .active(let point) = phase { hovered = node(at: point, space.size) } else { hovered = nil } }
            .onAppear { area = space.size; fit() }
            .onChange(of: space.size) { area = space.size; if isFitted { fit() } }
            .onChange(of: graph.nodes.map(\.id)) { hovered = nil; isFitted = true; fit() }
            .accessibilityLabel("Graph of \(graph.nodes.count) entries. The List button shows the same in words.")
        }
    }

    /// The whole graph in view, inside the plate's frame.
    private func fit() {
        guard let box = layout.bounds else { return }
        let room = CGSize(width: max(160, area.width - 170), height: max(140, area.height - 130))
        zoom = min(2, max(0.3, min(room.width / max(box.width, 1), room.height / max(box.height, 1))))
        pan = CGSize(width: -box.midX * zoom, height: -box.midY * zoom - 6)
    }

    private func place(_ index: Int, _ size: CGSize) -> CGPoint {
        CGPoint(x: size.width / 2 + pan.width + layout.points[index].x * zoom, y: size.height / 2 + pan.height + layout.points[index].y * zoom)
    }
    /// How large an entry is drawn: with the zoom, but never too small for its sign.
    private func radius(_ index: Int) -> CGFloat { layout.radii[index] * max(0.72, min(1.35, zoom)) }

    private func node(at point: CGPoint, _ size: CGSize) -> Int? {
        layout.points.indices.min { distance(place($0, size), point) < distance(place($1, size), point) }.flatMap { distance(place($0, size), point) < radius($0) + 5 ? $0 : nil }
    }
    private func distance(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }

    private func drag(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if panStart == nil, layout.held == nil {
                    if let index = node(at: value.startLocation, size) { layout.held = index } else { panStart = pan }
                }
                let moved = hypot(value.translation.width, value.translation.height)
                if let index = layout.held {
                    guard moved > 3 else { return }
                    layout.move(index, to: .init(x: (value.location.x - size.width / 2 - pan.width) / zoom, y: (value.location.y - size.height / 2 - pan.height) / zoom))
                    layout.warm(0.3)
                } else if let start = panStart { pan = CGSize(width: start.width + value.translation.width, height: start.height + value.translation.height)
                    if moved > 3 { isFitted = false }
                }
            }
            .onEnded { value in
                if let index = layout.held, hypot(value.translation.width, value.translation.height) <= 3, graph.nodes.indices.contains(index) { click(graph.nodes[index]) }
                layout.held = nil
                panStart = nil
            }
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        guard layout.points.count == graph.nodes.count else { return }
        let index = Dictionary(uniqueKeysWithValues: graph.nodes.enumerated().map { ($1.id, $0) }), chosen = picked.flatMap { index[$0] }
        var near: Set<Int> = []
        if let hovered { near.insert(hovered) }
        func isNear(_ edge: GraphEdge, _ a: Int, _ b: Int) -> Bool { hovered == a || hovered == b }
        // The lines of what is picked over the rest.
        for front in [false, true] {
            for edge in graph.edges {
                guard let a = index[edge.a], let b = index[edge.b] else { continue }
                let touched = isNear(edge, a, b), linked = touched || (hovered == nil && (chosen == a || chosen == b))
                guard linked == front else { continue }
                if touched { near.formUnion([a, b]) }
                let (p, q) = (place(a, size), place(b, size))
                // A slight bend, as drawn by hand, always to the same side.
                let bend = CGPoint(x: (p.x + q.x) / 2 - (q.y - p.y) * 0.07, y: (p.y + q.y) / 2 + (q.x - p.x) * 0.07)
                var line = Path()
                line.move(to: p); line.addQuadCurve(to: q, control: bend)
                let ink = linked ? Color.blas(.ink) : .blas(.graphLine).opacity(hovered != nil ? BlasLook.Ink.faded : BlasLook.Ink.edge + BlasLook.Ink.edgeWeight * min(1, edge.weight))
                context.stroke(line, with: .color(ink), style: .init(lineWidth: linked ? 1.4 : 1, dash: edge.isTrail ? [3.2, 4.3] : []))
            }
        }
        // Labels take the room there is: what is picked or near the pointer first, then the heaviest.
        let pins = graph.nodes.indices.map { i in let (c, r) = (place(i, size), radius(i)); return CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r) }
        func rank(_ i: Int) -> (Int, Double) { (i == chosen ? 2 : near.contains(i) ? 1 : 0, layout.radii[i]) }
        let order = graph.nodes.indices.sorted { rank($0) > rank($1) }
        for i in order.reversed() { pin(i, in: pins[i], isPicked: i == chosen, faded: hovered != nil && !near.contains(i) && i != chosen, context) }
        var taken: [CGRect] = []
        for i in order {
            let node = graph.nodes[i], isPicked = i == chosen, isFront = isPicked || near.contains(i)
            guard hovered == nil || isFront else { continue }
            let short = node.name.count > 34 ? node.name.prefix(32) + "…" : Substring(node.name)
            let label = context.resolve(Text(short).font(BlasType.mono(BlasLook.Size.mark, isPicked ? .semibold : node.pageID == nil ? .medium : .regular)).foregroundColor(isPicked ? .blas(.accent) : node.pageID == nil ? .blas(.ink) : .blas(.muted)))
            let measured = label.measure(in: CGSize(width: 260, height: 40))
            let box = CGRect(x: pins[i].midX - measured.width / 2, y: pins[i].maxY + 4, width: measured.width, height: measured.height), room = box.insetBy(dx: -4, dy: -1)
            guard isFront || (!taken.contains { $0.intersects(room) } && !pins.indices.contains { $0 != i && pins[$0].intersects(room) }) else { continue }
            taken.append(room)
            // On the plate's own colour, so a line under it doesn't run through the words.
            context.fill(Path(room), with: .color(.blas(.surface)))
            context.draw(label, in: box)
        }
    }

    private func pin(_ i: Int, in rect: CGRect, isPicked: Bool, faded: Bool, _ context: GraphicsContext) {
        let opacity = faded ? BlasLook.Ink.faded : 1, circle = Path(ellipseIn: isPicked ? rect.insetBy(dx: -2, dy: -2) : rect)
        context.fill(circle, with: .color(.blas(.paper)))
        context.stroke(circle, with: .color(isPicked ? .blas(.accent) : .blas(i == hovered ? .ink : .controlLine).opacity(opacity)), lineWidth: isPicked ? 2 : 1)
        let inset = rect.width * 0.17
        BlasGlyph.draw(BlasShape(graph.nodes[i].kind), in: rect.insetBy(dx: inset, dy: inset), context, tone: isPicked ? .accent : .ink, picked: isPicked, opacity: opacity)
    }
}
