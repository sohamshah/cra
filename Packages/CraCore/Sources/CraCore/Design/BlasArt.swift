import CoreGraphics
import Foundation

/// An SVG path's commands as a path. All that Blas's drawings use: M L H V C Q T Z, whole or relative.
public enum BlasPath {
    public static func path(_ commands: String) -> CGPath {
        let path = CGMutablePath()
        var read = Reader(commands), at = CGPoint.zero, start = CGPoint.zero, bend: CGPoint?
        while let command = read.command() {
            let relative = command.isLowercase
            func point() -> CGPoint? {
                guard let x = read.number(), let y = read.number() else { return nil }
                return relative ? CGPoint(x: at.x + x, y: at.y + y) : CGPoint(x: x, y: y)
            }
            var first = true
            repeat {
                var turned: CGPoint?
                switch Character(command.lowercased()) {
                case "m":
                    guard let to = point() else { return path }
                    // More pairs after a move are lines.
                    if first { path.move(to: to); start = to } else { path.addLine(to: to) }
                    at = to
                case "l":
                    guard let to = point() else { return path }
                    path.addLine(to: to); at = to
                case "h":
                    guard let x = read.number() else { return path }
                    at.x = relative ? at.x + x : x; path.addLine(to: at)
                case "v":
                    guard let y = read.number() else { return path }
                    at.y = relative ? at.y + y : y; path.addLine(to: at)
                case "c":
                    guard let one = point(), let two = point(), let to = point() else { return path }
                    path.addCurve(to: to, control1: one, control2: two); at = to
                case "q":
                    guard let control = point(), let to = point() else { return path }
                    path.addQuadCurve(to: to, control: control); (at, turned) = (to, control)
                case "t":
                    guard let to = point() else { return path }
                    let control = bend.map { CGPoint(x: 2 * at.x - $0.x, y: 2 * at.y - $0.y) } ?? at
                    path.addQuadCurve(to: to, control: control); (at, turned) = (to, control)
                case "z": path.closeSubpath(); at = start
                default: return path
                }
                bend = turned
                first = false
            } while command.lowercased() != "z" && read.hasNumber
        }
        return path
    }

    private struct Reader {
        private let text: [UInt8]
        private var i = 0
        init(_ string: String) { text = Array(string.utf8) }

        private mutating func skip() { while i < text.count, text[i] == 32 || text[i] == 44 || (9...13).contains(text[i]) { i += 1 } }
        mutating func command() -> Character? {
            skip()
            guard i < text.count, (65...90).contains(text[i]) || (97...122).contains(text[i]) else { return nil }
            defer { i += 1 }
            return Character(UnicodeScalar(text[i]))
        }
        var hasNumber: Bool {
            mutating get { skip(); return i < text.count && ((48...57).contains(text[i]) || [43, 45, 46].contains(text[i])) }
        }
        /// A second point or a sign starts the next number: "1.5.5-2" is three.
        mutating func number() -> CGFloat? {
            guard hasNumber else { return nil }
            let from = i
            var dotted = false
            while i < text.count {
                let c = text[i]
                if c == 46 { if dotted { break }; dotted = true }
                else if c == 43 || c == 45 { if i != from { break } }
                else if !(48...57).contains(c) { break }
                i += 1
            }
            return Double(String(decoding: text[from..<i], as: UTF8.self)).map { CGFloat($0) }
        }
    }
}

/// One of the kit's flat drawings (resources/brand/blas): its lines and shapes without their colours, which the app gives
/// them, as the kit's files take theirs from the web page's theme.
public struct BlasArt: @unchecked Sendable {
    public struct Part {
        public let path: CGPath
        /// A line's width; a shape has none and is filled.
        public let width: CGFloat?
        public let opacity: Double
        /// Hidden where `hole` is.
        public let isMasked: Bool
    }
    public let box: CGRect
    public let parts: [Part]
    /// Where the masked parts don't show.
    public let hole: CGPath?

    public init?(svg: Data) {
        let reader = SVGReader()
        let parser = XMLParser(data: svg)
        parser.delegate = reader
        guard parser.parse(), let box = reader.box, !reader.parts.isEmpty else { return nil }
        (self.box, parts, hole) = (box, reader.parts, reader.hole)
    }
}

private final class SVGReader: NSObject, XMLParserDelegate {
    var box: CGRect?
    var parts: [BlasArt.Part] = []
    var hole: CGPath?
    private var strokes: [Bool] = [], masks: [Bool] = [], inMask = 0

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        switch name {
        case "svg":
            let n = (attributes["viewBox"] ?? "").split(separator: " ").compactMap { Double($0) }
            if n.count == 4 { box = CGRect(x: n[0], y: n[1], width: n[2], height: n[3]) }
        case "g":
            strokes.append(attributes["stroke"] != nil || strokes.last == true)
            masks.append(attributes["mask"] != nil || masks.last == true)
        case "mask": inMask += 1
        case "path":
            guard let d = attributes["d"] else { return }
            var path = BlasPath.path(d)
            if inMask > 0 {
                // Black in the mask, with its own edge: nothing shows there.
                if let width = attributes["stroke-width"].flatMap(Double.init) { path = path.union(path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10)) }
                hole = path
                return
            }
            var place = Self.transform(attributes["transform"] ?? "")
            path = path.copy(using: &place) ?? path
            let width = strokes.last == true ? attributes["stroke-width"].flatMap(Double.init) ?? 1 : nil
            parts.append(.init(path: path, width: width.map { CGFloat($0) }, opacity: attributes["opacity"].flatMap(Double.init) ?? 1, isMasked: masks.last == true))
        default: break
        }
    }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "g" { strokes.removeLast(); masks.removeLast() } else if name == "mask" { inMask -= 1 }
    }

    /// `translate(x y) scale(s)`, in that order.
    private static func transform(_ text: String) -> CGAffineTransform {
        func numbers(_ name: String) -> [Double] {
            guard let open = text.range(of: name + "("), let close = text[open.upperBound...].firstIndex(of: ")") else { return [] }
            return text[open.upperBound..<close].split { $0 == " " || $0 == "," }.compactMap { Double($0) }
        }
        let move = numbers("translate"), scale = numbers("scale").first ?? 1
        return CGAffineTransform(translationX: move.first ?? 0, y: move.count > 1 ? move[1] : 0).scaledBy(x: scale, y: scale)
    }
}

/// "Impression", the opening: a blind stamp, one pass of light over it, and the clay that stays. One second, silent. The
/// kit's motion/impression.js says when what happens; all of it is on a stage 800 wide and 450 high.
public enum BlasOpening {
    public static let length = 1.0
    public static let stage = CGSize(width: 800, height: 450)
    /// The lockup's place on the stage: its file's units drawn at this scale, from this point.
    public static let lockup = (scale: 0.186, origin: CGPoint(x: 234.832, y: 146.136))

    public struct Frame: Equatable, Sendable {
        /// The light's middle on the stage, and how far the clay has followed it.
        public var lightX: Double, clayX: Double
        /// How much there is to see of the stamp's ground and its two edges.
        public var relief: Double, edges: Double
        /// Of the light on the field, and of the edge that catches it.
        public var beam: Double, glint: Double
        /// The flat still, and nothing else.
        public var isSettled: Bool
    }

    /// What the field, the stamp and the light are drawn in while it plays.
    public struct Colors: Sendable {
        public let relief: String, rim: String, cut: String, beam: String, glint: String
        public static func of(dark: Bool) -> Colors {
            dark ? .init(relief: "#211B17", rim: "#A08367", cut: "#080706", beam: "#A27250", glint: "#FFCEA5")
                : .init(relief: "#DACEBD", rim: "#FFF9ED", cut: "#987654", beam: "#FFF8E5", glint: "#B9653E")
        }
    }

    private static func smooth(_ ms: Double, _ from: Double, _ to: Double) -> Double {
        let x = min(1, max(0, (ms - from) / (to - from)))
        return x * x * (3 - 2 * x)
    }

    public static func frame(at t: Double) -> Frame {
        let ms = t * 1000
        let come = smooth(ms, 72, 275), left = 1 - smooth(ms, 585, 760), near = 1 - smooth(ms, 410, 690)
        let stamp = left * (0.76 + come * 0.24)
        return Frame(lightX: 192 + 148 * smooth(ms, 85, 676), clayX: 210 + 130 * smooth(ms, 226, 605), relief: stamp * 0.78, edges: stamp * 0.88,
                     beam: come * near * 0.82 * left, glint: come * near * 0.92 * left, isSettled: ms >= 760)
    }

    /// The first launch in Blas: the opening, then the cover's words, in place of the four colours that make Cra's mark.
    /// Escape ends it as it ends Cra's.
    public static let introLength = 1.5
    public static func intro(at t: Double, skippedAt: Double?) -> FirstLaunchIntro.Frame {
        if let skippedAt, skippedAt < introLength {
            let left = skippedAt + FirstLaunchIntro.skipFade - t
            let gone = left < 0.001 ? 1 : min(1, max(0, 1 - left / FirstLaunchIntro.skipFade))
            func up(_ value: Double) -> Double { value + (1 - value) * gone }
            let then = cover(at: skippedAt)
            return .init(stage: (1 - away(at: skippedAt)) * (1 - gone), show: 1 - gone, dots: [], mark: nil,
                         cover: gone == 1 ? .shown : .init(mark: up(then.mark), title: up(then.title), body: up(then.body), button: up(then.button)), ended: gone == 1)
        }
        return .init(stage: 1 - away(at: t), show: 1 - away(at: t), dots: [], mark: nil, cover: cover(at: t), ended: t >= introLength)
    }
    private static func away(at t: Double) -> Double { smooth(t * 1000, 1000, 1240) }
    /// The words come as the name goes: they stand where it stood.
    private static func cover(at t: Double) -> FirstLaunchIntro.Cover {
        let ms = t * 1000
        return .init(mark: smooth(ms, 1190, 1420), title: smooth(ms, 1200, 1440), body: smooth(ms, 1230, 1470), button: smooth(ms, 1260, 1500))
    }
}
