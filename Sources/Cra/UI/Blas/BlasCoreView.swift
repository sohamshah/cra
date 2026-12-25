import AppKit
import CraCore
import BlasKit
import SwiftUI

// The drawings made from what was read: a core of it with a layer for each week, and a shell for each name with a chamber
// for each month. Their lines are CraCore's (BlasStrata); this gives them the ink.

@MainActor
enum BlasCoreDrawing {
    static func seed(_ date: Date) -> UInt64 { UInt64(bitPattern: Int64(date.timeIntervalSince1970)) }
    /// Closer lines for pages that were come back to.
    static func spacing(_ returns: Double) -> CGFloat { min(1.3, max(0.72, 1.34 - 0.36 * (returns - 1))) }

    /// One layer from `top` down. `under`: the seed of the contact it lies on, which the next layer starts with.
    static func draw(_ layer: Layer, core: BlasCore, top: CGFloat, height: CGFloat, under: UInt64, isFirst: Bool, picked: Bool, dark: Bool, in context: GraphicsContext) {
        let ink = GraphicsContext.Shading.color(.blas(picked ? .onFocal : .graphLine).opacity(0.85))
        let ceiling = core.contact(top, seed: seed(layer.start), rough: isFirst ? 0 : 2.4), floor = core.contact(top + height, seed: under, rough: 2.4)
        let whole = Path(BlasCore.bed(ceiling, floor))
        var inside = context
        inside.clip(to: whole)
        // What is too thin to be told from a line is left out here; an open layer gives every number.
        let beds = layer.beds.filter { $0.pages * 20 >= layer.pages }, sum = CGFloat(beds.reduce(0) { $0 + $1.pages })
        var y = top, above = ceiling
        for (i, bed) in beds.enumerated() {
            guard let rock = BlasRock(rawValue: bed.kind.rawValue) else { continue }
            let next = y + height * CGFloat(bed.pages) / sum, own = seed(layer.start) &+ UInt64(i + 1) &* 7919
            let below = i == beds.count - 1 ? floor : core.contact(next, seed: own, rough: 1.6), shape = Path(BlasCore.bed(above, below))
            inside.fill(shape, with: .color(.blas(picked ? .focalFill : rock.ground)))
            var clipped = inside
            clipped.clip(to: shape)
            let pattern = core.pattern(rock, from: y, to: next, spacing: spacing(layer.returns), seed: own)
            // The darkest bed takes the ink itself.
            let strokes = rock == .code && !picked ? GraphicsContext.Shading.color(.blas(.ink).opacity(BlasLook.Ink.edgeWeight)) : ink
            clipped.stroke(Path(pattern.lines), with: strokes, lineWidth: 0.65)
            clipped.fill(Path(pattern.dots), with: strokes)
            if i > 0 { inside.stroke(Path(BlasCore.line(above)), with: ink, lineWidth: 0.8) }
            (y, above) = (next, below)
        }
        shade(core, from: top, to: top + height, dark: dark, in: inside)
        fossils(layer, core: core, top: top, height: height, picked: picked, in: inside)
        edges(core, from: top, to: top + height, in: context)
        context.stroke(Path(BlasCore.line(ceiling)), with: .color(.blas(.ink)), lineWidth: 1.1)
    }

    /// The shadow is ink on chalk. On the dark ground it is the ground itself, cut through the lines.
    private static func shade(_ core: BlasCore, from top: CGFloat, to bottom: CGFloat, dark: Bool, in context: GraphicsContext) {
        context.stroke(Path(core.shade(from: top - core.sag, to: bottom + core.sag)), with: .color(dark ? .blas(.canvas).opacity(BlasLook.Ink.engraving) : .blas(.ink).opacity(BlasLook.Ink.edge)), lineWidth: dark ? 0.9 : 0.6)
    }

    /// The mark, where something was saved: one for each, up to three.
    private static func fossils(_ layer: Layer, core: BlasCore, top: CGFloat, height: CGFloat, picked: Bool, in context: GraphicsContext) {
        let side: CGFloat = 15
        guard layer.saved > 0, height > side * 1.6 else { return }
        for i in 0..<min(3, layer.saved) {
            let across = core.width * (0.24 + 0.24 * CGFloat(i)) + CGFloat(seed(layer.start) >> (i * 4) & 15), hang = core.sag * sqrt(max(0, 1 - pow(2 * across / core.width - 1, 2)))
            let shape = Path(BlasFossil.path(in: CGRect(x: across - side / 2, y: top + hang + (height - side) * (i % 2 == 0 ? 0.42 : 0.62), width: side, height: side)))
            context.stroke(shape, with: .color(.blas(picked ? .focalFill : .paper)), style: .init(lineWidth: 5, lineJoin: .round))
            context.fill(shape, with: .color(.blas(picked ? .onFocal : .ink)))
        }
    }

    static func edges(_ core: BlasCore, from top: CGFloat, to bottom: CGFloat, dashed: Bool = false, in context: GraphicsContext) {
        var sides = Path()
        for x in [0.55, core.width - 0.55] { sides.move(to: CGPoint(x: x, y: top)); sides.addLine(to: CGPoint(x: x, y: bottom)) }
        context.stroke(sides, with: .color(.blas(dashed ? .controlLine : .ink)), style: .init(lineWidth: 1.1, dash: dashed ? [2.5, 3.5] : []))
    }

    /// Where it ends, below.
    static func floor(_ core: BlasCore, at y: CGFloat, under: UInt64, in context: GraphicsContext) {
        context.stroke(Path(BlasCore.line(core.contact(y, seed: under, rough: 2.4))), with: .color(.blas(.ink)), lineWidth: 1.1)
    }

    /// The round end on top: this week, still being laid down.
    static func face(_ core: BlasCore, at y: CGFloat, in context: GraphicsContext) {
        let face = core.face(y)
        context.fill(Path(ellipseIn: face), with: .color(.blas(.paper)))
        for ring in [0.8, 0.6, 0.4, 0.2] {
            context.stroke(Path(ellipseIn: face.insetBy(dx: face.width / 2 * (1 - ring), dy: face.height / 2 * (1 - ring))), with: .color(.blas(.graphLine)), lineWidth: 0.6)
        }
        context.stroke(Path(ellipseIn: face.insetBy(dx: 0.55, dy: 0.55)), with: .color(.blas(.ink)), lineWidth: 1.1)
    }
}

/// A layer's piece of the core, as high as the row it stands in. It hangs over into the next row, whose own piece begins on
/// the same line.
struct BlasCorePiece: View {
    let layer: Layer
    let under: UInt64
    var width = BlasLook.core
    var isFirst = false, isLast = false, picked = false
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let core = BlasCore(width: width), room = core.sag + 6
        Canvas { context, size in
            let height = size.height - room * 2
            BlasCoreDrawing.draw(layer, core: core, top: room, height: height, under: under, isFirst: isFirst, picked: picked, dark: scheme == .dark, in: context)
            if isFirst { BlasCoreDrawing.face(core, at: room, in: context) }
            if isLast { BlasCoreDrawing.floor(core, at: room + height, under: under, in: context) }
        }
        .padding(.vertical, -room)
        .frame(width: core.width)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Weeks without a page: nothing was laid down, and the core's sides are only guessed.
struct BlasCoreGap: View {
    let above: UInt64
    var width = BlasLook.core
    /// The layer over it is out of the core and took its floor with it.
    var isOut = false
    var body: some View {
        let core = BlasCore(width: width), room = core.sag + 6
        Canvas { context, size in
            BlasCoreDrawing.edges(core, from: room, to: size.height - room, dashed: true, in: context)
            if !isOut { BlasCoreDrawing.floor(core, at: room, under: above, in: context) }
        }
        .padding(.vertical, -room).frame(width: core.width).allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Where the core was, beside a layer that is out of it: its sides, dashed.
struct BlasCoreGuides: View {
    var width = BlasLook.core
    var body: some View {
        HStack(spacing: 0) { side; Spacer(minLength: 0); side }.frame(width: width).allowsHitTesting(false).accessibilityHidden(true)
    }
    private var side: some View {
        GeometryReader { place in Path { $0.move(to: .zero); $0.addLine(to: CGPoint(x: 0, y: place.size.height)) }.stroke(.blas(.controlLine), style: .init(lineWidth: 1.1, dash: [2.5, 3.5])) }.frame(width: 1.1)
    }
}

/// What a kind of reading looks like in the core.
struct BlasRockSample: View {
    let rock: BlasRock
    var size = CGSize(width: 30, height: 18)
    var body: some View {
        Canvas { context, area in
            let all = Path(CGRect(origin: .zero, size: area))
            var context = context
            context.clip(to: all)
            context.fill(all, with: .color(.blas(rock.ground)))
            // From the middle of a wide core, where its surface is nearly flat.
            let core = BlasCore(width: 300)
            context.translateBy(x: -core.width / 2 + area.width / 2, y: -core.sag)
            let pattern = core.pattern(rock, from: 0, to: area.height, seed: 11)
            let ink = GraphicsContext.Shading.color(rock == .code ? .blas(.ink).opacity(BlasLook.Ink.edgeWeight) : .blas(.graphLine))
            context.stroke(Path(pattern.lines), with: ink, lineWidth: 0.7)
            context.fill(Path(pattern.dots), with: ink)
        }
        .frame(width: size.width, height: size.height)
        .overlay { Rectangle().strokeBorder(.blas(.controlLine), lineWidth: 1) }
        .accessibilityHidden(true)
    }
}

/// How reading about a name grew: a shell with one chamber a month. A click on a chamber lists its pages.
struct BlasGrowth: View {
    let months: [(month: Date, pages: Int)]
    var pick: (Date) -> Void
    @State private var hovered: Int?

    private var shell: BlasShell? { BlasShell(counts: months.map(\.pages), in: CGRect(x: 0, y: 0, width: BlasLook.shell, height: BlasLook.shell).insetBy(dx: 2, dy: 2)) }

    var body: some View {
        if let shell {
            VStack(spacing: 8) {
                Canvas { context, _ in
                    for chamber in shell.chambers where !chamber.isLine {
                        context.fill(Path(shell.shape(chamber)), with: .color(chamber.index == hovered ? .blas(.focalFill) : chamber.index % 2 == 0 ? .blas(.surface) : .blas(.paper)))
                    }
                    context.stroke(Path(shell.ribs), with: .color(.blas(.graphLine)), lineWidth: 0.6)
                    context.stroke(Path(shell.walls), with: .color(.blas(.ink)), lineWidth: 0.8)
                    context.stroke(Path(shell.outline), with: .color(.blas(.ink)), style: .init(lineWidth: 1.2, lineJoin: .round))
                }
                .frame(width: BlasLook.shell, height: BlasLook.shell)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    if case .active(let point) = phase { let now = shell.chamber(at: point).flatMap { $0.isLine ? nil : $0.index }; if now != hovered { hovered = now } } else { hovered = nil }
                }
                .onTapGesture { if let hovered, months.indices.contains(hovered) { pick(months[hovered].month) } }
                BlasFacts(caption).lineLimit(1).fixedSize()
            }
            .help("One chamber for each month. A wider chamber has more pages.")
            .accessibilityElement()
            .accessibilityLabel("Pages by month. " + months.filter { $0.pages > 0 }.suffix(12).map { "\(Self.name($0.month)): \($0.pages)" }.joined(separator: ", "))
        }
    }

    private var caption: String {
        if let hovered, months.indices.contains(hovered) { return "\(Self.name(months[hovered].month)): \(months[hovered].pages) page\(months[hovered].pages == 1 ? "" : "s")" }
        return months.first.map { "Growing since \(Self.name($0.month))" } ?? ""
    }
    private static func name(_ month: Date) -> String { month.formatted(.dateTime.month(.wide).year()) }
}

/// The fossil being uncovered, over and over, while an answer is on its way.
struct BlasWorking: View {
    var side: CGFloat = 20
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: ReduceMotion.isOn)) { time in
            Canvas { context, size in
                let shape = Path(BlasFossil.path(in: CGRect(origin: .zero, size: size))), part = ReduceMotion.isOn ? 1 : time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.round) / Self.round
                context.fill(shape, with: .color(.blas(.rule)))
                // As the light passes in the opening: leaning, and from the left. The clay stays a moment, then the next pass takes it.
                let x = size.width * (part * 2.6 - 0.5), lean = size.height * 0.27
                var clay = context
                clay.clip(to: Path { path in
                    path.addLines([CGPoint(x: x - size.width * 1.1 + lean, y: 0), CGPoint(x: x + lean, y: 0), CGPoint(x: x - lean, y: size.height), CGPoint(x: x - size.width * 1.1 - lean, y: size.height)])
                    path.closeSubpath()
                })
                if ReduceMotion.isOn { context.fill(shape, with: .color(.blas(.accent))) } else { clay.fill(shape, with: .color(.blas(.accent))) }
            }
        }
        .frame(width: side, height: side)
        .accessibilityLabel("Answering")
    }
    private static let round = 1.7
}
