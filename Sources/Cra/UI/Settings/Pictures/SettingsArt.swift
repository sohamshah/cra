import SwiftUI

// The parts Settings pictures are drawn from. A setting that changes how Cra looks carries a
// picture the way Arc's Max pane does (an 88×56 drawing on a pastel, in a white frame): a few
// parts of a browser window put together to show the change. Pictures keep their colours in dark mode,
// as Arc's do. In this fork's look they are engravings instead (ArtBox, ArtBar, ArtHatch and the `art` colours): square,
// outlined in ink, on chalk or on kiln black.

/// A picture's colours: the tile, the window's sidebar (a space colour) and the ink for the
/// part the setting is about.
struct ArtTint {
    let bg: Color
    let theme: Color
    let ink: Color
    /// The sidebar's ground is cut in lines, not filled (this fork's look).
    var hatched = false

    /// A pastel, or in this fork's look the one set of its tones: near one colour, with clay for the part the setting is about.
    private static func tint(bg: Color, theme: Color, ink: Color) -> ArtTint { ForkIdentity.wearsItsLook ? fossil : ArtTint(bg: bg, theme: theme, ink: ink) }
    private static let fossil = ArtTint(bg: .blas(.surface), theme: .blas(.rule), ink: .blas(.focalFill), hatched: true)

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }

    static let lavender = tint(bg: rgb(0.86, 0.84, 0.97), theme: rgb(0.68, 0.64, 0.92), ink: rgb(0.40, 0.33, 0.82))
    static let mint = tint(bg: rgb(0.81, 0.93, 0.87), theme: rgb(0.48, 0.77, 0.63), ink: rgb(0.12, 0.52, 0.36))
    static let peach = tint(bg: rgb(0.99, 0.88, 0.80), theme: rgb(0.95, 0.66, 0.50), ink: rgb(0.84, 0.38, 0.16))
    static let sky = tint(bg: rgb(0.81, 0.89, 0.98), theme: rgb(0.50, 0.68, 0.94), ink: rgb(0.15, 0.40, 0.84))
    static let rose = tint(bg: rgb(0.98, 0.85, 0.89), theme: rgb(0.92, 0.57, 0.67), ink: rgb(0.80, 0.22, 0.40))
    static let lemon = tint(bg: rgb(0.99, 0.94, 0.76), theme: rgb(0.94, 0.80, 0.36), ink: rgb(0.70, 0.50, 0.04))
    static let slate = tint(bg: rgb(0.88, 0.89, 0.92), theme: rgb(0.62, 0.65, 0.71), ink: rgb(0.28, 0.31, 0.39))
    static let mauve = tint(bg: rgb(0.89, 0.83, 0.90), theme: rgb(0.66, 0.53, 0.68), ink: rgb(0.45, 0.27, 0.52))

    /// Page text and other neutral marks.
    static let line = Color.look(.rule, Color(white: 0.84))
    static let faint = Color.look(.hover, Color(white: 0.92))
}

/// The 88×56 tile a picture is drawn on; parts sit at points from its top left with `.at`.
struct ArtCanvas<Content: View>: View {
    let tint: ArtTint
    @ViewBuilder let content: Content
    var body: some View {
        ZStack(alignment: .topLeading) {
            tint.bg
            content
        }
        .frame(width: 88, height: 56, alignment: .topLeading)
    }
}

/// A picture that looks the same whenever `key` is the same. One that loops over a list holds closures, which never
/// compare equal, so its row was built again on every change of any setting (SettingsRowBuilds).
struct ArtKeyed<Key: Hashable & Sendable, Content: View>: View, Equatable {
    let key: Key
    @ViewBuilder let content: Content

    nonisolated static func == (a: Self, b: Self) -> Bool { a.key == b.key }

    var body: some View { content }
}

extension View {
    /// Places a part `x`, `y` points into its ArtCanvas (or any top-left-aligned stack).
    func at(_ x: CGFloat, _ y: CGFloat) -> some View { offset(x: x, y: y) }
    /// The soft shadow under windows, cards and keys.
    func artLift(_ radius: CGFloat = 1.5) -> some View { shadow(color: .artShade(0.18), radius: radius, y: 0.6) }
    /// The ink round a window, a sidebar and a card in this fork's look, whose pictures have no shadows.
    @ViewBuilder func artEdge(_ corner: CGFloat = 0) -> some View {
        if ForkIdentity.wearsItsLook { overlay { ArtBox(corner).strokeBorder(Color.artEdge, lineWidth: 0.7) } } else { self }
    }
}

extension Color {
    /// The pictures' white and black: paper and ink in this fork's look, light on dark in dark mode.
    static let artPaper = Color.look(.paper, .white)
    static let artInk = Color.look(.ink, .black)
    /// A grey on the pictures' white: as much ink as it is dark.
    static func artGrey(_ white: Double) -> Color { ForkIdentity.wearsItsLook ? .blas(.ink).opacity(1 - white) : Color(white: white) }
    /// What stays dark, or light, in both appearances: a dark page, an agent's face.
    static func artNight(_ cras: Color) -> Color { ForkIdentity.wearsItsLook ? Color(hex: BlasLook.Tone.canvas.hex(dark: true)) : cras }
    static let artDay = ForkIdentity.wearsItsLook ? Color(hex: BlasLook.Tone.canvas.hex(dark: false)) : .white
    /// A soft shadow's colour. An engraving has none.
    static func artShade(_ opacity: Double) -> Color { ForkIdentity.wearsItsLook ? .clear : .black.opacity(opacity) }
    static let artEdge = Color.blas(.ink).opacity(BlasLook.Ink.edgeWeight)
}
extension ShapeStyle where Self == Color {
    static var artPaper: Color { .artPaper }
    static var artInk: Color { .artInk }
}

/// A rounded rectangle, cut square in this fork's look.
struct ArtBox: InsettableShape {
    let corner: CGFloat
    let style: RoundedCornerStyle
    var inset: CGFloat = 0
    init(_ corner: CGFloat, _ style: RoundedCornerStyle = .continuous) { (self.corner, self.style) = (corner, style) }

    func path(in rect: CGRect) -> Path {
        if ForkIdentity.wearsItsLook { return Path(rect.insetBy(dx: inset, dy: inset)) }
        let whole = RoundedRectangle(cornerRadius: corner, style: style)
        return inset == 0 ? whole.path(in: rect) : whole.inset(by: inset).path(in: rect)
    }
    func inset(by amount: CGFloat) -> ArtBox { var box = self; box.inset += amount; return box }
    /// The ground of something that floats: plain, or paper with an edge.
    func sheet(_ color: Color = .artPaper) -> some View { fill(color).artEdge(corner) }
}

/// A capsule, or a plain stroke in this fork's look: a line of text, a pill.
struct ArtBar: InsettableShape {
    var inset: CGFloat = 0
    func path(in rect: CGRect) -> Path {
        if ForkIdentity.wearsItsLook { return Path(rect.insetBy(dx: inset, dy: inset)) }
        return inset == 0 ? Capsule().path(in: rect) : Capsule().inset(by: inset).path(in: rect)
    }
    func inset(by amount: CGFloat) -> ArtBar { var bar = self; bar.inset += amount; return bar }
    func sheet() -> some View { fill(Color.artPaper).artEdge() }
}

/// A ground of close slanted lines, as an engraver makes a tone.
struct ArtHatch: Shape {
    var step: CGFloat = 2
    func path(in rect: CGRect) -> Path {
        var lines = Path()
        var x = rect.minX - rect.height
        while x < rect.maxX {
            lines.move(to: CGPoint(x: x, y: rect.maxY)); lines.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            x += step
        }
        return lines
    }
}

/// The sidebar's ground: the space's colour, or the lines that stand for it.
struct ArtGround: View {
    let tint: ArtTint
    var body: some View {
        if tint.hatched {
            Color.blas(.hover).overlay { ArtHatch().stroke(.blas(.engraving), lineWidth: 0.35) }.clipped()
        } else {
            tint.theme
        }
    }
}

/// The traffic lights, 2.2 pt across.
struct ArtLights: View {
    var body: some View {
        HStack(spacing: 1.2) {
            ForEach(["#FF5F57", "#FEBC2E", "#28C840"], id: \.self) { Circle().fill(Color.look(.muted, Color(hex: $0))).frame(width: 2.2, height: 2.2) }
        }
    }
}

/// Lines of page text: grey capsules of mixed lengths.
struct ArtLines: View {
    var count = 4
    var width: CGFloat = 30
    var height: CGFloat = 2
    var spacing: CGFloat = 2.5
    var color = ArtTint.line
    private static let lengths: [CGFloat] = [1, 0.75, 0.9, 0.55, 0.85, 0.65]
    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(0..<count, id: \.self) { i in
                ArtBar().fill(color).frame(width: width * Self.lengths[i % Self.lengths.count], height: height)
            }
        }
    }
}

/// A browser window: the sidebar in the space colour with tab rows, the page as a white card
/// inset 2 pt (or filling the window edge to edge), an optional toolbar across the page.
struct ArtWindow<Page: View>: View {
    var tint: ArtTint
    var width: CGFloat = 70
    var height: CGFloat = 46
    var sidebar = true
    var rows = 4
    var selected: Int? = 1
    var toolbar = false
    var edgeToEdge = false
    /// Edge to edge, the page keeps its rounded corners (#582).
    var roundedPage = false
    /// The room round the page in the picture's points, in place of the usual 2 (Margin, #366).
    var margin: CGFloat? = nil
    /// The sidebar and the window's ground a dark glass over what is behind the window (#366).
    var glass = false
    /// The sidebar, and the traffic lights in its top row, on the window's right (#464).
    var sidebarOnRight = false
    @ViewBuilder var page: Page

    private let sidebarWidth: CGFloat = 18

    var body: some View {
        let right = sidebar && sidebarOnRight
        let inset: CGFloat = edgeToEdge ? 0 : margin ?? 2
        let x: CGFloat = right ? inset : sidebar ? sidebarWidth : inset
        // Where the sidebar's column starts.
        let column: CGFloat = right ? width - sidebarWidth : 0
        ZStack(alignment: .topLeading) {
            if glass {
                Color.artInk.opacity(0.5)
                tint.theme.opacity(0.3)
            } else {
                ArtGround(tint: tint)
            }
            ArtLights().at(column + 3, 3.5)
            if sidebar {
                ForEach(0..<rows, id: \.self) { i in
                    ArtBox(1)
                        .fill(i == selected ? Color.artPaper.opacity(0.95) : Color.look(.rule, .white.opacity(0.45)))
                        .frame(width: sidebarWidth - 5, height: 3.2)
                        .at(column + 2.5, 10 + CGFloat(i) * 5.2)
                }
            }
            ZStack(alignment: .topLeading) {
                Color.artPaper
                VStack(alignment: .leading, spacing: 0) {
                    if toolbar {
                        ArtBar().fill(ArtTint.faint).frame(width: 20, height: 3).padding(.leading, 3).frame(height: 6)
                        Rectangle().fill(ArtTint.faint).frame(height: 0.6)
                    }
                    page
                }
            }
            .frame(width: right ? width - sidebarWidth - inset : width - x - inset, height: height - 2 * inset, alignment: .topLeading)
            .clipShape(ArtBox(edgeToEdge ? (roundedPage ? 4 : 0) : 2.5))
            .artEdge()
            .at(x, inset)
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .clipShape(ArtBox(4))
        .artEdge()
        .artLift()
    }
}

extension ArtWindow where Page == AnyView {
    /// A window whose page is a few lines of text.
    init(tint: ArtTint, width: CGFloat = 70, height: CGFloat = 46, sidebar: Bool = true, rows: Int = 4,
         selected: Int? = 1, toolbar: Bool = false, edgeToEdge: Bool = false) {
        self.init(tint: tint, width: width, height: height, sidebar: sidebar, rows: rows, selected: selected,
                  toolbar: toolbar, edgeToEdge: edgeToEdge) {
            AnyView(ArtLines(count: 4, width: (width - 30) * 0.8).padding(.leading, 4).padding(.top, 5))
        }
    }
}

/// One sidebar row drawn large: favicon, title, white when it is the open tab.
struct ArtTabRow: View {
    var favicon: Color = ArtTint.line
    var width: CGFloat = 46
    var title: CGFloat = 0.6
    var selected = false
    var symbol: String?
    /// An emoji in the favicon's place, as a folder draws one under More folder icons.
    var emoji: String?
    var ink: Color = .artInk
    var height: CGFloat = 9
    /// The title's size against Arc's 14 pt (Settings ▸ Tabs ▸ Text size).
    var text: CGFloat = 1
    /// The selected fill's corner (Settings ▸ Design ▸ Sidebar ▸ Tab size ▸ Corners); Arc's at 2.5.
    var corner: CGFloat = 2.5
    /// A tab's own colour behind its row (Settings ▸ Design ▸ Sidebar ▸ Tab colors).
    var fill: Color?

    var body: some View {
        HStack(spacing: 3) {
            if let emoji {
                Text(emoji).font(.system(size: 4.4)).frame(width: 5, height: 5)
            } else if let symbol {
                Image(systemName: symbol).font(.system(size: 5, weight: .bold)).foregroundStyle(ink).frame(width: 5, height: 5)
            } else {
                ArtBox(1.2).fill(favicon).frame(width: 5, height: 5)
            }
            ArtBar().fill(Color.artInk.opacity(selected ? 0.35 : 0.22)).frame(width: (width - 14) * title * text, height: 2.2 * text)
        }
        .padding(.horizontal, 3)
        .frame(width: width, height: height, alignment: .leading)
        .background(ArtBox(corner).fill(selected ? Color.artPaper : fill ?? Color.artPaper.opacity(0.001)))
        .artLiftIf(selected)
    }
}

/// A piece of sidebar drawn large: the space colour behind rows stacked on a 10 pt pitch.
struct ArtSidebar<Content: View>: View {
    var tint: ArtTint
    var width: CGFloat = 52
    var height: CGFloat = 50
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 1) { content }
            .padding(3)
            .frame(width: width, height: height, alignment: .topLeading)
            .background(ArtGround(tint: tint).clipShape(ArtBox(4)))
            .artEdge()
            .artLift()
    }
}

/// A white card floating over the picture: a Peek, a popover, the command bar, a menu.
struct ArtCard<Content: View>: View {
    var width: CGFloat
    var height: CGFloat
    var corner: CGFloat = 3
    @ViewBuilder var content: Content
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.artPaper
            content
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .clipShape(ArtBox(corner))
        .artEdge(corner)
        .shadow(color: .artShade(0.25), radius: 2.5, y: 1)
    }
}

/// An SF Symbol mark in a picture.
struct ArtSymbol: View {
    let name: String
    var size: CGFloat = 12
    var color: Color = .artInk
    var weight: Font.Weight = .semibold
    var body: some View {
        Image(systemName: name).font(.system(size: size, weight: weight)).foregroundStyle(color)
    }
}

/// The pointer, black with a white rim.
struct ArtCursor: View {
    var size: CGFloat = 10
    var body: some View {
        ZStack {
            Image(systemName: "cursorarrow").font(.system(size: size + 1.4, weight: .black)).foregroundStyle(.artPaper)
            Image(systemName: "cursorarrow").font(.system(size: size, weight: .regular)).foregroundStyle(.artInk)
        }
        .shadow(color: .artShade(0.25), radius: 0.8, y: 0.4)
    }
}

/// A favorite's tile with a logo in it.
struct ArtFavorite: View {
    var logo: Color
    var symbol: String?
    var width: CGFloat = 16
    var height: CGFloat = 12
    var selected = false
    var body: some View {
        ArtBox(2.5)
            .fill(Color.artPaper.opacity(selected ? 1 : 0.55))
            .frame(width: width, height: height)
            .overlay {
                if let symbol {
                    ArtSymbol(name: symbol, size: 5.5, color: logo, weight: .bold)
                } else {
                    ArtBox(1.2).fill(logo).frame(width: 5, height: 5)
                }
            }
    }
}

extension View {
    @ViewBuilder func artLiftIf(_ on: Bool) -> some View {
        if on { artLift(1) } else { self }
    }
}
