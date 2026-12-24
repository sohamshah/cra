import AppKit
import BlasKit
import CoreText
import CraCore
import SwiftUI

// Blas's colours, type and drawings for its views. What they are is BlasLook's (CraCore); this is how a view asks for them.

extension NSColor {
    /// Light or dark by where it is drawn.
    static func blas(_ tone: BlasLook.Tone) -> NSColor { blasTones[tone]! }
    static func blas(_ tone: BlasLook.Tone, dark: Bool) -> NSColor { NSColor(Color(hex: tone.hex(dark: dark))) }
    private static let blasTones: [BlasLook.Tone: NSColor] = Dictionary(uniqueKeysWithValues: BlasLook.Tone.allCases.map { tone in
        let (light, dark) = (blas(tone, dark: false), blas(tone, dark: true))
        return (tone, NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
    })
}

extension Color {
    static func blas(_ tone: BlasLook.Tone) -> Color { Color(nsColor: .blas(tone)) }
}
extension ShapeStyle where Self == Color {
    static func blas(_ tone: BlasLook.Tone) -> Color { Color.blas(tone) }
}

/// Fraunces for names, Geist Mono for times and short labels. The Mac's own font does the rest.
enum BlasType {
    enum Weight: String { case regular = "Regular", medium = "Medium", semibold = "SemiBold" }

    static func display(_ size: CGFloat) -> Font { Font(nsDisplay(size) as CTFont) }
    static func mono(_ size: CGFloat, _ weight: Weight = .regular) -> Font { Font(nsMono(size, weight) as CTFont) }

    static func nsDisplay(_ size: CGFloat) -> NSFont {
        displayFace.map { CTFontCreateWithFontDescriptor($0, size, nil) as NSFont } ?? NSFont(descriptor: NSFont.systemFont(ofSize: size, weight: .semibold).fontDescriptor.withDesign(.serif)!, size: size)!
    }
    static func nsMono(_ size: CGFloat, _ weight: Weight = .regular) -> NSFont {
        monoFaces[weight.rawValue].map { CTFontCreateWithFontDescriptor($0, size, nil) as NSFont }
            ?? .monospacedSystemFont(ofSize: size, weight: weight == .regular ? .regular : weight == .medium ? .medium : .semibold)
    }

    /// Read from the app's own files and never registered, so a copy the Mac has under the same name changes nothing.
    private static func faces(_ file: String, _ type: String) -> [CTFontDescriptor] {
        guard let url = Bundle.main.url(forResource: file, withExtension: type, subdirectory: "fonts") else { return [] }
        return CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor] ?? []
    }
    private static let displayFace = faces("Fraunces-Display", "ttf").first
    private static let monoFaces: [String: CTFontDescriptor] = Dictionary(faces("GeistMono", "woff2").compactMap { face in
        (CTFontDescriptorCopyAttribute(face, kCTFontNameAttribute) as? String).map { (String($0.split(separator: "-").last ?? ""), face) }
    }, uniquingKeysWith: { first, _ in first })

    /// `cra://debug?blas=look`: whether both came from the app's files.
    static var readout: String { "title=\(displayFace == nil ? "system" : nsDisplay(10).familyName ?? "none") label=\(monoFaces["Medium"] == nil ? "system" : nsMono(10, .medium).familyName ?? "none")" }
}

/// The kit's flat drawings, read once.
@MainActor
enum BlasPicture {
    static let lockup = art("lockup")
    static let atlas = art("atlas-engraving")
    static let journal = art("journal-leaves")
    static let slip = art("blank-slip")
    static let clay = Bundle.main.url(forResource: "clay-fossil", withExtension: "png", subdirectory: "brand/blas").flatMap(NSImage.init(contentsOf:))

    private static func art(_ name: String) -> BlasArt? {
        Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "brand/blas").flatMap { try? Data(contentsOf: $0) }.flatMap(BlasArt.init(svg:))
    }
}

/// One of the kit's drawings in one colour, whole in its frame, or covering it (`covers`).
struct BlasDrawing: View {
    let art: BlasArt?
    var tone: BlasLook.Tone
    var covers = false

    var body: some View {
        if let art {
            Canvas { context, size in
                let scale = covers ? max(size.width / art.box.width, size.height / art.box.height) : min(size.width / art.box.width, size.height / art.box.height)
                context.translateBy(x: size.width / 2, y: size.height / 2)
                context.scaleBy(x: scale, y: scale)
                context.translateBy(x: -art.box.midX, y: -art.box.midY)
                var masked = context
                if let hole = art.hole { masked.clip(to: Path(hole), options: .inverse) }
                for part in art.parts {
                    let ink = GraphicsContext.Shading.color(.blas(tone).opacity(part.opacity)), into = part.isMasked ? masked : context
                    if let width = part.width { into.stroke(Path(part.path), with: ink, style: .init(lineWidth: width, lineCap: .round, lineJoin: .round)) }
                    else { into.fill(Path(part.path), with: ink, style: .init(eoFill: true)) }
                }
            }
            .aspectRatio(covers ? nil : art.box.width / art.box.height, contentMode: .fit)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// What kind of thing it is, as a sign.
struct BlasGlyph: View {
    let shape: BlasShape
    var size: CGFloat = BlasLook.Size.glyph
    var picked = false
    var tone = BlasLook.Tone.ink
    var body: some View {
        Canvas { context, area in Self.draw(shape, in: CGRect(origin: .zero, size: area), context, tone: picked ? .accent : tone, picked: picked) }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    /// The kit draws them on a square of 24 with lines of 1.6. A line never gets thinner than one the eye can follow.
    static func draw(_ shape: BlasShape, in rect: CGRect, _ context: GraphicsContext, tone: BlasLook.Tone, picked: Bool = false, opacity: Double = 1) {
        var inside = context
        let scale = rect.width / 24
        inside.translateBy(x: rect.minX, y: rect.minY)
        inside.scaleBy(x: scale, y: scale)
        let style = StrokeStyle(lineWidth: max(1.6, 1 / max(scale, 0.01)), lineCap: .round, lineJoin: .round), outline = Path(shape.outline)
        if picked { inside.fill(outline, with: .color(.blas(.focalFill))) }
        inside.stroke(outline, with: .color(.blas(tone).opacity(opacity)), style: style)
        inside.stroke(Path(shape.detail), with: .color(picked ? .blas(.onFocal) : .blas(tone).opacity(opacity)), style: style)
    }
}

extension BlasShape {
    init(_ kind: EntityKind) {
        switch kind {
        case .topic: self = .topic; case .person: self = .person; case .organization: self = .organization; case .place: self = .place
        case .project: self = .project; case .paper: self = .paper; case .product: self = .product
        }
    }
    init(_ kind: GraphNode.Kind) {
        switch kind { case .entity(let kind): self.init(kind); case .page(let kind): self = kind == .paper || kind == .pdf ? .paper : .page }
    }
}

// MARK: Words

/// A short label: Geist Mono, in capitals, spaced.
struct BlasLabel: View {
    let text: String
    var tone = BlasLook.Tone.muted
    init(_ text: String, tone: BlasLook.Tone = .muted) { (self.text, self.tone) = (text, tone) }
    var body: some View {
        Text(text).font(BlasType.mono(BlasLook.Size.label, .medium)).tracking(BlasLook.Size.label * BlasLook.labelTracking).textCase(.uppercase).foregroundStyle(.blas(tone))
    }
}

/// A line that only divides.
struct BlasRule: View {
    var vertical = false
    var body: some View { Rectangle().fill(.blas(.rule)).frame(width: vertical ? 1 : nil, height: vertical ? nil : 1).accessibilityHidden(true) }
}

/// The name of a view, over it its number and what it is, and beside it what it holds.
struct BlasHeader: View {
    let number: String
    let kind: String
    let title: String
    var intro = ""
    var edition = ""
    var count = ""
    @State private var width: CGFloat = 0

    var body: some View {
        // Beside the name while both fit on their lines, under it where they don't.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom, spacing: 22) {
                name
                Spacer(minLength: 0)
                if hasFacts {
                    VStack(alignment: .trailing, spacing: 4) { facts }
                        .lineLimit(1).fixedSize()
                        .padding(.leading, 18)
                        .overlay(alignment: .leading) { BlasRule(vertical: true) }
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                name
                if hasFacts { HStack(alignment: .firstTextBaseline, spacing: 10) { facts }.lineLimit(1) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 26).padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private var hasFacts: Bool { !edition.isEmpty || !count.isEmpty }
    @ViewBuilder private var facts: some View {
        if !edition.isEmpty { BlasLabel(edition) }
        if !count.isEmpty { Text(count).font(.system(size: BlasLook.Size.body)).monospacedDigit().foregroundStyle(.blas(.muted)) }
    }
    private var name: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                BlasLabel(number, tone: .ink)
                Rectangle().fill(.blas(.controlLine)).frame(width: 1, height: 11)
                BlasLabel(kind)
            }
            Text(title).blasDisplay(BlasLook.Size.title(width: width)).foregroundStyle(.blas(.ink)).fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if !intro.isEmpty { Text(intro).font(.system(size: BlasLook.Size.intro)).foregroundStyle(.blas(.muted)).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

// MARK: Plates

/// A framed sheet with a line of labels along its top, as a plate in a book has its figure's number.
struct BlasPlate<Head: View, Content: View>: View {
    var tone = BlasLook.Tone.surface
    @ViewBuilder let head: Head
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) { head }.padding(.horizontal, 15).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            BlasRule()
            content
        }
        .background(.blas(tone))
        .overlay { Rectangle().strokeBorder(.blas(.rule), lineWidth: 1) }
    }
}

/// The plate's inner frame: a hairline with ticks, and a bracket at three corners.
struct BlasPlateFrame: View {
    var body: some View {
        Canvas { context, size in
            var lines = Path()
            let inner = CGRect(origin: .zero, size: size).insetBy(dx: 26, dy: 24)
            guard inner.width > 80, inner.height > 80 else { return }
            lines.addRect(inner)
            for i in 1..<4 {
                let x = inner.minX + inner.width * CGFloat(i) / 4, y = inner.minY + inner.height * CGFloat(i) / 4
                for (from, to) in [(CGPoint(x: x, y: inner.minY), CGPoint(x: x, y: inner.minY + 6)), (CGPoint(x: x, y: inner.maxY - 6), CGPoint(x: x, y: inner.maxY)),
                                   (CGPoint(x: inner.minX, y: y), CGPoint(x: inner.minX + 6, y: y)), (CGPoint(x: inner.maxX - 6, y: y), CGPoint(x: inner.maxX, y: y))] {
                    lines.move(to: from); lines.addLine(to: to)
                }
            }
            let outer = CGRect(origin: .zero, size: size).insetBy(dx: 15, dy: 13)
            lines.addLines([CGPoint(x: outer.minX, y: outer.minY + 13), CGPoint(x: outer.minX, y: outer.minY), CGPoint(x: outer.minX + 13, y: outer.minY)])
            lines.addLines([CGPoint(x: outer.maxX - 13, y: outer.minY), CGPoint(x: outer.maxX, y: outer.minY), CGPoint(x: outer.maxX, y: outer.minY + 13)])
            lines.addLines([CGPoint(x: outer.maxX, y: outer.maxY - 13), CGPoint(x: outer.maxX, y: outer.maxY), CGPoint(x: outer.maxX - 13, y: outer.maxY)])
            lines.addLines([CGPoint(x: outer.minX + 13, y: outer.maxY), CGPoint(x: outer.minX, y: outer.maxY), CGPoint(x: outer.minX, y: outer.maxY - 13)])
            context.stroke(lines, with: .color(.blas(.rule)), lineWidth: 0.8)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

// MARK: Things to press

/// A button: a square edge, filled with ink where it is the thing to do.
struct BlasButton: ButtonStyle {
    var isMain = false
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: BlasLook.Size.body, weight: isMain ? .medium : .regular))
            .lineLimit(1)
            .foregroundStyle(isMain ? .blas(.canvas) : .blas(.ink))
            .padding(.horizontal, 12).frame(minHeight: 28)
            .background(isMain ? Color.blas(.ink) : hovered || configuration.isPressed ? .blas(.hover) : .clear)
            .overlay { if !isMain { Rectangle().strokeBorder(.blas(.controlLine), lineWidth: 1) } }
            .opacity(!enabled ? 0.45 : isMain && (hovered || configuration.isPressed) ? 0.86 : 1)
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
    }
}

/// A row to press, in a list between lines.
struct BlasRowButton: ButtonStyle {
    var selected = false
    @State private var hovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(selected ? Color.blas(.canvas) : hovered || configuration.isPressed ? .blas(.hover) : .clear)
            .onHover { hovered = $0 }
    }
}

/// A small square switch: a filter, or what a question may use. Clay says that it is on.
struct BlasChipStyle: ButtonStyle {
    var on = false
    @State private var hovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(on ? .blas(.accent) : .blas(.ink))
            .padding(.horizontal, 9).frame(minHeight: 25)
            .background(hovered || configuration.isPressed ? Color.blas(.hover) : on ? .blas(.paper) : .clear)
            .overlay { Rectangle().strokeBorder(on ? .blas(.accent) : .blas(.rule), lineWidth: 1) }
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
    }
}

/// One of a few, side by side with their edges shared.
struct BlasChoice<Value: Hashable>: View {
    let name: String
    let options: [(value: Value, title: String)]
    @Binding var picked: Value
    var body: some View {
        HStack(spacing: -1) {
            ForEach(options, id: \.value) { option in
                let isPicked = option.value == picked
                Button { picked = option.value } label: { Text(option.title).font(BlasType.mono(BlasLook.Size.label, .medium)).lineLimit(1).fixedSize() }
                    .buttonStyle(BlasChipStyle(on: isPicked)).zIndex(isPicked ? 1 : 0)
                    .accessibilityAddTraits(isPicked ? .isSelected : [])
            }
        }.accessibilityElement(children: .contain).accessibilityLabel(name)
    }
}

extension View {
    /// A name in Fraunces, spaced as it is drawn: this cut is close already, and any closer the words of a title run together.
    func blasDisplay(_ size: CGFloat) -> some View { font(BlasType.display(size)) }

    /// Where something is typed: paper with a square edge, in ink while it has the keyboard.
    func blasField(focused: Bool = false) -> some View {
        background(.blas(.paper)).overlay { Rectangle().strokeBorder(focused ? .blas(.ink) : .blas(.controlLine), lineWidth: 1) }
    }
}

/// A field of one line.
struct BlasField: TextFieldStyle {
    @FocusState private var focused: Bool
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration.textFieldStyle(.plain).font(.system(size: BlasLook.Size.body)).focused($focused).padding(.horizontal, 9).padding(.vertical, 6).blasField(focused: focused)
    }
}
