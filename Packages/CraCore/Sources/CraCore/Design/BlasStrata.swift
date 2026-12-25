import CoreGraphics
import Foundation

/// The kinds of reading in a layer, each a rock with a pattern of its own, as a geologist's log tells them apart without
/// colour.
public enum BlasRock: String, CaseIterable, Sendable {
    case pages, papers, code, posts, videos, documents

    public var name: String {
        switch self { case .pages: "Pages"; case .papers: "Papers"; case .code: "Code"; case .posts: "Posts and talks"; case .videos: "Videos"; case .documents: "Documents" }
    }
    /// What it is drawn on.
    public var ground: BlasLook.Tone {
        switch self { case .pages: .surface; case .papers, .videos: .paper; case .code: .rule; case .posts: .canvas; case .documents: .hover }
    }
}

/// A stretch of a drilled core, seen a little from above: a cylinder whose beds bend with it. It gives lines and shapes, and
/// the view that draws them gives the ink. The same numbers always make the same drawing.
public struct BlasCore: Sendable {
    public let width: CGFloat
    /// How far a level line hangs down in the middle.
    public let sag: CGFloat
    /// A cutting instead of a core: the beds seen from the front, side by side with the frame.
    public let isLevel: Bool
    public init(width: CGFloat) { (self.width, sag, isLevel) = (width, (width * 0.075).rounded(), false) }
    /// A cutting this wide, its beds bent down by `sag` in the middle.
    public init(cutting width: CGFloat, sag: CGFloat = 0) { (self.width, self.sag, isLevel) = (width, sag, true) }

    /// Half the way round, unrolled.
    private var length: CGFloat { isLevel ? width : .pi * width / 2 }
    /// A place on the unrolled surface, `s` along it and `y` down.
    private func place(_ s: CGFloat, _ y: CGFloat) -> CGPoint {
        if isLevel { return CGPoint(x: s, y: y + sag * sin(s / max(width, 1) * .pi)) }
        let turn = min(max(s / length, 0), 1) * .pi - .pi / 2
        return CGPoint(x: width / 2 * (1 + sin(turn)), y: y + sag * cos(turn))
    }

    /// Where one bed lies on the next, from the left edge to the right: never quite level.
    public func contact(_ y: CGFloat, seed: UInt64, rough: CGFloat = 2) -> [CGPoint] {
        var draw = BlasDice(seed)
        let waves = (0..<3).map { i in (turns: 1.3 + 2.1 * CGFloat(i) + draw.unit(), phase: draw.unit() * 2 * .pi, size: rough / CGFloat(i + 1) * (0.4 + 0.6 * draw.unit())) }
        return (0...44).map { i in
            let part = CGFloat(i) / 44
            return place(part * length, y + waves.reduce(0) { $0 + $1.size * sin(part * $1.turns * 2 * .pi + $1.phase) })
        }
    }

    public static func line(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points)
        return path
    }
    /// What lies between two contacts.
    public static func bed(_ top: [CGPoint], _ bottom: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: top + bottom.reversed())
        path.closeSubpath()
        return path
    }

    /// The end that was cut first: the drill's round face.
    public func face(_ y: CGFloat) -> CGRect { CGRect(x: 0, y: y - sag, width: width, height: sag * 2) }

    /// The shadow on its right side and the turn of its left one, as an engraver cuts them: upright lines that close up.
    public func shade(from top: CGFloat, to bottom: CGFloat) -> CGPath {
        let path = CGMutablePath()
        func stroke(_ x: CGFloat) {
            let hang = sag * sqrt(max(0, 1 - pow(2 * x / width - 1, 2)))
            path.move(to: CGPoint(x: x, y: top + hang)); path.addLine(to: CGPoint(x: x, y: bottom + hang))
        }
        var x = width - 1.4, step: CGFloat = 1.5
        while x > width * 0.87 { stroke(x); x -= step; step *= 1.16 }
        x = 1.6; step = 1.9
        while x < width * 0.05 { stroke(x); x += step; step *= 1.35 }
        return path
    }

    /// The pattern of a rock from `top` to `bottom`, to be clipped to its bed. `spacing` under 1 closes it up.
    public func pattern(_ rock: BlasRock, from top: CGFloat, to bottom: CGFloat, spacing: CGFloat = 1, seed: UInt64) -> (lines: CGPath, dots: CGPath) {
        let lines = CGMutablePath(), dots = CGMutablePath()
        var draw = BlasDice(seed ^ 0x5bd1e995)
        let first = top - sag - 6, last = bottom + 6
        func run(_ from: CGFloat, _ to: CGFloat, _ y: CGFloat, wobble: CGFloat = 0, phase: CGFloat = 0) {
            let steps = max(2, Int((to - from) / 7))
            lines.addLines(between: (0...steps).map { i in
                let s = from + (to - from) * CGFloat(i) / CGFloat(steps)
                return place(s, y + wobble * sin(s / 19 + phase))
            })
        }
        switch rock {
        case .pages:
            var y = first
            while y < last {
                // A leaf breaks off here and there.
                var s: CGFloat = 0
                let phase = draw.unit() * 6
                while s < length {
                    let to = min(length, s + 46 + draw.unit() * 130)
                    run(s, to, y, wobble: 0.7, phase: phase)
                    s = to + 4 + draw.unit() * 7
                }
                y += (3.7 + draw.unit() * 1.1) * spacing
            }
        case .papers:
            let course = 8.4 * spacing, brick = 21 * (0.6 + 0.4 * spacing)
            var y = first, odd = false
            while y < last {
                run(0, length, y)
                var s = odd ? brick / 2 : 0
                while s < length { lines.move(to: place(s, y)); lines.addLine(to: place(s, y + course)); s += brick }
                y += course; odd.toggle()
            }
        case .code:
            var y = first, odd = false
            while y < last {
                var s: CGFloat = (odd ? 8 : 0) - draw.unit() * 3
                while s < length { let to = min(length, s + 9 + draw.unit() * 3); if s >= 0 { run(s, to, y) }; s = to + 5.5 }
                y += 4.6 * spacing; odd.toggle()
            }
        case .posts:
            let row = 8.2 * spacing
            var y = first, odd = false
            while y < last {
                var s: CGFloat = odd ? 6 : 0
                while s < length {
                    let rx = 2.6 + draw.unit() * 3.1, ry = min(row * 0.46, rx * (0.55 + draw.unit() * 0.25)), middle = place(s + draw.unit() * 2, y + (draw.unit() - 0.5) * 2)
                    // Flatter towards the sides, where the surface turns away.
                    let turned = isLevel ? 1 : max(0.25, cos(min(max(s / length, 0), 1) * .pi - .pi / 2))
                    lines.addEllipse(in: CGRect(x: middle.x - rx * turned, y: middle.y - ry, width: rx * 2 * turned, height: ry * 2))
                    s += 11.5 * (0.7 + 0.3 * spacing) + draw.unit() * 2
                }
                y += row; odd.toggle()
            }
        case .videos:
            let step = 4.9 * spacing
            var y = first, odd = false
            while y < last {
                var s: CGFloat = odd ? step / 2 : 0
                while s < length {
                    let at = place(s + (draw.unit() - 0.5) * 1.6, y + (draw.unit() - 0.5) * 1.6), r = 0.55 + draw.unit() * 0.4
                    dots.addEllipse(in: CGRect(x: at.x - r, y: at.y - r, width: r * 2, height: r * 2))
                    s += step
                }
                y += step * 0.8; odd.toggle()
            }
        case .documents:
            let set: CGFloat = 13 * spacing
            var y = first, odd = false
            while y < last {
                run(0, length, y)
                var s: CGFloat = -10
                while s < length + 10 {
                    let lean: CGFloat = odd ? 9 : -9
                    lines.move(to: place(s, y)); lines.addQuadCurve(to: place(s + lean, y + set), control: place(s + lean * 0.25, y + set * 0.6))
                    s += 5.6 * spacing
                }
                y += set; odd.toggle()
            }
        }
        return (lines, dots)
    }
}

/// A shell that grew as something was read about: one chamber a month, wider for a month with more pages, and only a thin line
/// for a month without any. It winds from the middle outwards, so the newest is at its mouth.
public struct BlasShell: Sendable {
    /// One chamber, in the order it grew.
    public struct Chamber: Sendable {
        public let index: Int
        /// The angles it lies between, in radians, growing outwards.
        public let from: CGFloat, to: CGFloat
        public var isLine: Bool { to - from < BlasShell.thin * 1.01 }
    }
    public let chambers: [Chamber]
    public let box: CGRect
    private let middle: CGPoint
    private let start: CGFloat, end: CGFloat, size: CGFloat

    /// How much wider the shell gets with a whole turn.
    private static let growth: CGFloat = 2.05
    static let thin: CGFloat = 4.5 * .pi / 180

    /// `counts`: pages in each month, the oldest first. nil without any.
    public init?(counts: [Int], in rect: CGRect) {
        let counts = Array(counts.drop { $0 == 0 })
        guard let most = counts.max(), most > 0 else { return nil }
        // A little under a turn of plain shell, then the months; long histories get narrower chambers, not more turns.
        let widest = min(58, max(20, 1000 / CGFloat(counts.count))) * .pi / 180
        var angle: CGFloat = 0
        chambers = counts.enumerated().map { i, count in
            let wide = count == 0 ? Self.thin : max(Self.thin * 2, widest * (0.34 + 0.66 * sqrt(CGFloat(count) / CGFloat(most))))
            defer { angle += wide }
            return Chamber(index: i, from: angle, to: angle + wide)
        }
        end = angle
        start = -2.2 * .pi
        // Its mouth looks to the lower left, as a shell lies in a plate.
        let turn = CGFloat.pi * 0.86 - angle
        func reach(_ a: CGFloat) -> CGPoint { let r = pow(Self.growth, (a - angle) / (2 * .pi)); return CGPoint(x: r * cos(a + turn), y: r * sin(a + turn)) }
        // The mouth bows out over the last whorl.
        let lip = (0...12).map { i -> CGPoint in
            let t = CGFloat(i) / 12, end = angle, a = end + 0.13 * sin(t * .pi) + 0.05 * t, out = reach(a), part = (1 + (Self.growth - 1) * t) / Self.growth
            return CGPoint(x: out.x * part, y: out.y * part)
        }
        let around = stride(from: angle - 2 * .pi, through: angle, by: 0.03).map(reach) + lip
        let left = around.map(\.x).min()!, right = around.map(\.x).max()!, top = around.map(\.y).min()!, bottom = around.map(\.y).max()!
        size = min(rect.width / (right - left), rect.height / (bottom - top))
        middle = CGPoint(x: rect.midX - size * (left + right) / 2, y: rect.midY - size * (top + bottom) / 2)
        box = CGRect(x: middle.x + left * size, y: middle.y + top * size, width: (right - left) * size, height: (bottom - top) * size)
        self.turn = turn
    }
    private let turn: CGFloat

    /// A place on the whorl: `across` is 0 on its inner side and 1 on its outer one.
    private func place(_ angle: CGFloat, _ across: CGFloat) -> CGPoint {
        let outer = size * pow(Self.growth, (angle - end) / (2 * .pi)), inner = outer / Self.growth
        let r = inner + (outer - inner) * across
        return CGPoint(x: middle.x + r * cos(angle + turn), y: middle.y + r * sin(angle + turn))
    }
    /// The wall between two chambers, bent back in its middle.
    private func wall(_ angle: CGFloat) -> [CGPoint] { (0...12).map { i in let t = CGFloat(i) / 12; return place(angle - 0.16 * sin(t * .pi) + 0.05 * t, t) } }

    /// The mouth, which bows out.
    private var mouth: [CGPoint] { (0...12).map { i in let t = CGFloat(i) / 12; return place(end + 0.13 * sin(t * .pi) + 0.05 * t, t) } }

    /// The outer line of the shell, and the walls.
    public var outline: CGPath {
        let path = CGMutablePath()
        path.addLines(between: stride(from: start, to: end + 0.05, by: 0.04).map { place($0, 1) } + [place(end + 0.05, 1)])
        path.addLines(between: mouth)
        return path
    }
    public var walls: CGPath {
        let path = CGMutablePath()
        for chamber in chambers { path.addLines(between: wall(chamber.from)) }
        return path
    }
    public func shape(_ chamber: Chamber) -> CGPath {
        let path = CGMutablePath(), steps = max(3, Int((chamber.to - chamber.from) / 0.05))
        let outer = (0...steps).map { place(chamber.from + 0.05 + (chamber.to - chamber.from) * CGFloat($0) / CGFloat(steps), 1) }
        let inner = (0...steps).map { place(chamber.from + (chamber.to - chamber.from) * CGFloat($0) / CGFloat(steps), 0) }
        path.addLines(between: wall(chamber.from) + outer + (chamber.to >= end ? mouth : wall(chamber.to)).reversed() + inner.reversed())
        path.closeSubpath()
        return path
    }
    /// The ribs: short strokes in from both sides of the whorl, longer on the side away from the light.
    public var ribs: CGPath {
        let path = CGMutablePath()
        var angle = start + 0.4, odd = false
        while angle < end - 0.02 {
            let outer = size * pow(Self.growth, (angle - end) / (2 * .pi))
            if outer > 7 {
                let light = (1 + cos(angle + turn - .pi * 0.25)) / 2, long = (0.14 + 0.3 * light) * (odd ? 0.62 : 1)
                func rib(_ from: CGFloat, _ to: CGFloat) { path.addLines(between: (0...5).map { i in let t = from + (to - from) * CGFloat(i) / 5; return place(angle - 0.16 * sin(t * .pi) + 0.05 * t, t) }) }
                rib(1, 1 - long)
                rib(0, 0.05 + 0.11 * (1 - light) * (odd ? 0.6 : 1))
            }
            // Near enough the same distance apart all the way out.
            angle += min(0.35, 3.1 / max(outer, 1)); odd.toggle()
        }
        return path
    }
    /// The chamber at a point, the outer whorl first.
    public func chamber(at point: CGPoint) -> Chamber? { chambers.reversed().first { shape($0).contains(point) } }
}

/// Numbers that look thrown and are the same each time.
struct BlasDice {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> CGFloat { CGFloat(next() >> 11) / CGFloat(1 << 53) }
}
