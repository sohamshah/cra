import CraCore
import BlasKit
import SwiftUI

struct BlasGraphView: View {
    @Environment(BlasFreshness.self) private var fresh
    let entity: Int64?
    var open: (BlasAddress) -> Void
    @State private var graph = GraphData()
    @State private var layout = GraphLayout(GraphData())
    @State private var pan = CGSize.zero
    @State private var panStart: CGSize?
    @State private var zoom = 1.0
    @State private var zoomStart: Double?
    /// The view is as `fit` left it: nobody has moved it or zoomed since.
    @State private var isFitted = false
    @State private var hovered: Int?
    @State private var span = 0
    @State private var loaded = false
    @State private var area = CGSize(width: 900, height: 700)
    private let service = BlasService.shared

    var body: some View {
        ZStack(alignment: .topLeading) {
            GeometryReader { space in
                TimelineView(.animation(minimumInterval: 1 / 60, paused: layout.isSettled)) { timeline in
                    Canvas { context, size in draw(context, size) }
                        .onChange(of: timeline.date) { if !layout.isSettled { layout.step() } }
                }
                .contentShape(Rectangle())
                .gesture(drag(space.size))
                .gesture(MagnifyGesture().onChanged { value in zoomStart = zoomStart ?? zoom; zoom = min(4, max(0.25, (zoomStart ?? 1) * value.magnification)); isFitted = false }.onEnded { _ in zoomStart = nil })
                .onContinuousHover { phase in if case .active(let point) = phase { hovered = node(at: point, space.size) } else { hovered = nil } }
                .onAppear { area = space.size }
                .onChange(of: space.size) { area = space.size; if isFitted { fit(layout) } }
                .accessibilityLabel("Graph of \(graph.nodes.count) names and pages. People & Topics lists the same names.")
            }
            HStack {
                if entity == nil {
                    Picker("Span", selection: $span) { Text("All time").tag(0); Text("Year").tag(365); Text("Month").tag(30); Text("Week").tag(7) }.pickerStyle(.segmented).labelsHidden().fixedSize()
                } else { Button { open(BlasAddress(.graph)) } label: { Label("Whole Graph", systemImage: "chevron.left") } }
                Spacer()
                // Left out where it doesn't fit: People & Topics says the same in words.
                ViewThatFits(in: .horizontal) { legend; Color.clear.frame(width: 0, height: 0) }
            }.padding(16)
            if loaded, graph.nodes.isEmpty { BlasEmpty(title: "The graph is empty", detail: "It grows from the pages you read: each name on them is a point, joined to the names it appears with.").padding(40).padding(.top, 30) }
        }
        .task(id: "\(entity ?? 0) \(span)") { await load(keeping: false) }
        .onChange(of: fresh.revision) { Task { await load(keeping: true) } }
    }

    private var legend: some View {
        HStack {
            ForEach(EntityKind.allCases.filter { kind in graph.nodes.contains { $0.kind == .entity(kind) } }, id: \.self) { kind in
                HStack(spacing: 4) { Circle().fill(BlasText.color(kind)).frame(width: 7, height: 7); Text(BlasText.name(kind)) }.font(.system(size: BlasLook.Size.caption)).foregroundStyle(.secondary)
            }
        }.lineLimit(1).fixedSize()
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
        if keeping { next.warm(0.15) } else { next.settle(220); fit(next) }
        hovered = nil
        graph = made
        layout = next
    }

    /// The whole graph in view, clear of the controls over it.
    private func fit(_ layout: GraphLayout) {
        guard let box = layout.bounds else { return }
        let room = CGSize(width: max(200, area.width - 150), height: max(200, area.height - 130))
        zoom = min(2.2, max(0.35, min(room.width / max(box.width, 1), room.height / max(box.height, 1))))
        pan = CGSize(width: -box.midX * zoom, height: -box.midY * zoom + 14)
        isFitted = true
    }

    private func place(_ index: Int, _ size: CGSize) -> CGPoint {
        CGPoint(x: size.width / 2 + pan.width + layout.points[index].x * zoom, y: size.height / 2 + pan.height + layout.points[index].y * zoom)
    }

    private func node(at point: CGPoint, _ size: CGSize) -> Int? {
        layout.points.indices.min { distance(place($0, size), point) < distance(place($1, size), point) }.flatMap { distance(place($0, size), point) < max(10, layout.radii[$0] * zoom + 5) ? $0 : nil }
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
                if let index = layout.held, hypot(value.translation.width, value.translation.height) <= 3, graph.nodes.indices.contains(index) {
                    let node = graph.nodes[index]
                    if let page = node.pageID { open(BlasAddress(.page, id: page)) } else if node.id == entity { open(BlasAddress(.name, id: node.id)) } else { open(BlasAddress(.graph, id: node.id)) }
                }
                layout.held = nil
                panStart = nil
            }
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        guard layout.points.count == graph.nodes.count else { return }
        let index = Dictionary(uniqueKeysWithValues: graph.nodes.enumerated().map { ($1.id, $0) })
        var near: Set<Int> = []
        if let hovered { near.insert(hovered) }
        for edge in graph.edges {
            guard let a = index[edge.a], let b = index[edge.b] else { continue }
            let touched = hovered == a || hovered == b
            if touched { near.formUnion([a, b]) }
            var line = Path()
            line.move(to: place(a, size)); line.addLine(to: place(b, size))
            context.stroke(line, with: .color(.primary.opacity(touched ? BlasLook.Ink.edgeNear : hovered == nil ? BlasLook.Ink.edge + BlasLook.Ink.edgeWeight * min(1, edge.weight) : BlasLook.Ink.edgeFaded)), lineWidth: touched ? 1.4 : 1)
            if touched, let relation = edge.relation {
                let (p, q) = (place(a, size), place(b, size))
                context.draw(Text(relation).font(.system(size: BlasLook.Size.badge)).foregroundColor(.secondary), at: CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2))
            }
        }
        // Labels take the room there is, the heaviest names first.
        var taken: [CGRect] = []
        for i in graph.nodes.indices.sorted(by: { (near.contains($0) ? 1 : 0, layout.radii[$0]) > (near.contains($1) ? 1 : 0, layout.radii[$1]) }) {
            let node = graph.nodes[i], point = place(i, size), radius = layout.radii[i] * max(0.6, min(1.6, zoom)), faded = hovered != nil && !near.contains(i)
            let circle = Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
            switch node.kind {
            case .entity(let kind): context.fill(circle, with: .color(BlasText.color(kind).opacity(faded ? 0.2 : 0.85)))
            case .page:
                context.fill(circle, with: .color(Color(nsColor: .textBackgroundColor)))
                context.stroke(circle, with: .color(.primary.opacity(faded ? BlasLook.Ink.pageRingFaded : BlasLook.Ink.pageRing)), lineWidth: 1.2)
            }
            guard !faded else { continue }
            let short = node.name.count > 34 ? node.name.prefix(32) + "…" : Substring(node.name)
            let label = context.resolve(Text(short).font(.system(size: node.pageID == nil ? BlasLook.Size.caption : BlasLook.Size.badge, weight: node.pageID == nil ? .medium : .regular)).foregroundColor(node.pageID == nil ? .primary : .secondary))
            let measured = label.measure(in: CGSize(width: 260, height: 40))
            let box = CGRect(x: point.x - measured.width / 2, y: point.y + radius + 2, width: measured.width, height: measured.height)
            guard near.contains(i) || !taken.contains(where: { $0.intersects(box.insetBy(dx: -3, dy: -1)) }) else { continue }
            taken.append(box)
            context.draw(label, in: box)
        }
    }
}
