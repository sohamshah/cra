import CoreGraphics

/// The look of Blas, from its brand kit (brand/blas/README.md): fired clay on chalk or on kiln black. They are this
/// fork's own, not Arc's, so nothing here is measured from it; what Arc's vocabulary has a role for is read from `Design`.
public enum BlasLook {
    /// A colour by what it is for. There is one hue, clay, and it says one thing: this is what you have picked, or the
    /// link to follow from it. A person, a topic and a project differ by shape (BlasShape), never by colour.
    public enum Tone: String, CaseIterable, Sendable {
        /// The page itself.
        case canvas
        /// Beside or under it: the rail, a plate, a day's head.
        case surface
        /// What is read or typed on: the inspector, a field.
        case paper
        case ink, muted
        /// The picked thing's name, mark and edge.
        case accent
        /// The picked thing filled in; not for text.
        case focalFill
        /// A detail on that fill.
        case onFocal
        /// A line that only divides.
        case rule
        /// A line that is the edge of something to press or type in.
        case controlLine
        case graphLine
        case engraving
        case hover

        public func hex(dark: Bool) -> String { dark ? pair.dark : pair.light }

        private var pair: (light: String, dark: String) {
            switch self {
            case .canvas: ("#F2EADF", "#171412")
            case .surface: ("#E8DDCD", "#211B17")
            case .paper: ("#F8F0E4", "#2B231D")
            case .ink: ("#181512", "#F2EADF")
            case .muted: ("#615348", "#BBAA98")
            case .accent: ("#8A432C", "#E49A76")
            case .focalFill: ("#AC593A", "#E49A76")
            case .onFocal: ("#F8F0E4", "#171412")
            case .rule: ("#BDB09E", "#4D3E34")
            case .controlLine, .graphLine: ("#827464", "#897565")
            case .engraving: ("#A49380", "#705D4E")
            case .hover: ("#E1D3C0", "#352B24")
            }
        }
    }

    /// A tone as Cra's own palettes hold their colours.
    public static func rgb(_ tone: Tone, dark: Bool) -> RGB { rgb(tone.hex(dark: dark)) }
    public static func rgb(_ glaze: Glaze) -> RGB { rgb(glaze.hex) }
    private static func rgb(_ hex: String) -> RGB { HexColor.components(hex).map { RGB($0.r, $0.g, $0.b) } ?? .black }

    public enum Size {
        /// Blas Slip: a view's name, smaller where the view is narrow.
        public static func title(width: CGFloat) -> CGFloat { min(52, max(34, (width * 0.05).rounded())) }
        /// Blas Slip: a page's or a person's own name, which may be long.
        public static func name(_ text: String) -> CGFloat { text.count > 80 ? 24 : text.count > 40 ? 28 : 38 }
        public static let day: CGFloat = 30
        public static let entry: CGFloat = 25
        public static let numeral: CGFloat = 24
        public static let empty: CGFloat = 28
        public static let panelTitle: CGFloat = 20
        /// On the picture of all the layers, which is a sheet of 1200 by 1800.
        public static let poster: CGFloat = 112
        public static let posterText: CGFloat = 21
        /// Blas Slip: what is pressed, and what names a part of a view.
        public static let place: CGFloat = 14
        public static let button: CGFloat = 13
        public static let chip: CGFloat = 12.5
        public static let label: CGFloat = 12
        /// The word in the member card's stamp.
        public static let stamp: CGFloat = 9
        /// The Mac's font: what is read.
        public static let field: CGFloat = 16
        public static let intro: CGFloat = 15
        public static let lead: CGFloat = Design.TypeSize.rowTitle
        public static let body: CGFloat = Design.TypeSize.body
        public static let note: CGFloat = Design.TypeSize.tooltip
        public static let caption: CGFloat = Design.TypeSize.caption
        public static let facts: CGFloat = 11.5
        public static let code: CGFloat = 11.5
        public static let glyph: CGFloat = 18
        public static let smallGlyph: CGFloat = 15
        /// From this size the mark shows its clay; below it is flat.
        public static let clayFrom: CGFloat = 100
    }
    /// Colours for a space, by the glaze or the clay each one is. Outside the memory a space's colour is the user's own.
    public enum Glaze: String, CaseIterable, Sendable {
        case chalk, ash, celadon, chun, shino, terracotta, ironRed, cobalt, tenmoku

        public var hex: String {
            switch self {
            case .chalk: "#EFE4D4"; case .ash: "#C7BB9C"; case .celadon: "#A3C2B0"; case .chun: "#8FAABF"; case .shino: "#E7B28C"
            case .terracotta: "#AC593A"; case .ironRed: "#7E2F22"; case .cobalt: "#2F4B7C"; case .tenmoku: "#3D2720"
            }
        }
        public var name: String { self == .ironRed ? "Iron red" : rawValue.capitalized }
        /// The grain a new space gets with it.
        public static let grain = 0.3
    }
    /// The two cuts of Blas Slip. The logo's own weight fills in at small sizes, so there it is drawn lighter and more open.
    public enum Cut: String, CaseIterable, Sendable {
        case display = "Display", text = "Text"
        public init(size: CGFloat) { self = size >= 22 ? .display : .text }
        public var file: String { "BlasSlip-" + rawValue }
    }
    /// The rail beside the pages.
    public static let rail: CGFloat = 202
    /// The kit's least width for the lockup is 100.
    public static let railLockup: CGFloat = 122
    /// In a page narrower than `narrow` the rail has only the mark and the numbers.
    public static let foldedRail: CGFloat = 54
    public static let narrow: CGFloat = 640
    /// The core in Layers, and where there is little room; the least height of a layer, with room for its two lines, and of
    /// the thickest.
    public static let core: CGFloat = 172
    public static let narrowCore: CGFloat = 76
    public static let layer: ClosedRange<CGFloat> = 50...128
    /// A shell beside a name.
    public static let shell: CGFloat = 196
    /// The widest slip over a page.
    public static let notice: CGFloat = 660
    /// From this width a view has room for a second column.
    public static let wide: CGFloat = 820
    /// From this width a layer's pages and its searches stand side by side.
    public static let pair: CGFloat = 660
    /// The edges are square, as a plate's and a slip's are. Only what a finger's width is round: a chip's focus, an icon.
    public enum Radius {
        public static let icon: CGFloat = 2
        /// What a corner of Arc's becomes: cut, with only the burr taken off.
        public static let cut: CGFloat = 2
        /// What Settings' Corners slider starts from, as a share of Arc's: a tab, a tile and the page card then come out as `cut`.
        public static let share: CGFloat = 0.2
    }
    /// A corner measured from Arc, as this app draws it: Arc's own, or cut where it wears its look.
    public static func corner(_ arc: CGFloat) -> CGFloat { ForkIdentity.wearsItsLook ? min(arc, Radius.cut) : arc }
    /// The bar of clay down the leading edge of what is open.
    public enum Rail {
        public static let bar: CGFloat = 3
    }
    /// How strongly the engraved lines lie under a view.
    public enum Ink {
        public static let engraving = 0.8
        /// An edge or a node while another one is looked at.
        public static let faded = 0.28
        public static let edge = 0.42
        /// Words on clay that say less than the ones beside them; an outline on a stamp; a tile under the pointer on clay.
        public static let quiet = 0.85
        public static let outline = 0.55
        public static let pressed = 0.2
        /// Clay under selected text, and the paper of a bar the user has set to glass.
        public static let selection = 0.32
        public static let glass = 0.78
        public static let edgeWeight = 0.5
    }
}

/// What kinds of thing there are in the graph, by shape: told apart without colour, at any size. On a square of 24, y down;
/// the first path is the outline, which a picked one fills, and the rest are its details.
public enum BlasShape: String, CaseIterable, Sendable {
    case page, topic, person, project, paper, organization, place, product

    public var paths: [String] {
        switch self {
        case .page: ["M6 5.25H18Q18.75 5.25 18.75 6V18Q18.75 18.75 18 18.75H6Q5.25 18.75 5.25 18V6Q5.25 5.25 6 5.25Z", "M8.7 10H15.3M8.7 13.8H14"]
        case .topic: ["M12 3L21 12L12 21L3 12Z", "M12 9.4V14.6M9.4 12H14.6"]
        case .person: [circle(12, 12, 7.5), circle(12, 12, 1.8)]
        case .project: ["M8 4.6H16L20 12L16 19.4H8L4 12Z", "M9.4 12H14.6"]
        case .paper: ["M6 4.5H14L18 8.5V19.5H6Z", "M13.5 4.5V9.2H18M9 13.2H15.1M9 16H13.8"]
        // Three the kit has no drawing for, in its line: a house front, a stake in the ground, a box with a lid.
        case .organization: ["M4.6 19.4V9.6L12 4.4L19.4 9.6V19.4Z", "M9.4 19.4V13.4H14.6V19.4"]
        case .place: ["M12 20.6L5.2 9.6Q4.6 4.2 12 4.2Q19.4 4.2 18.8 9.6Z", "M9.6 9.4H14.4"]
        case .product: ["M4.8 7.2H19.2V18.8H4.8Z", "M4.8 11H19.2M10.4 11V13.6H13.6V11"]
        }
    }

    public var outline: CGPath { BlasPath.path(paths[0]) }
    public var detail: CGPath { BlasPath.path(paths.dropFirst().joined(separator: " ")) }

    private func circle(_ x: Double, _ y: Double, _ r: Double) -> String {
        let k = r * 0.5523
        return "M\(x + r) \(y)C\(x + r) \(y + k) \(x + k) \(y + r) \(x) \(y + r)C\(x - k) \(y + r) \(x - r) \(y + k) \(x - r) \(y)"
            + "C\(x - r) \(y - k) \(x - k) \(y - r) \(x) \(y - r)C\(x + k) \(y - r) \(x + r) \(y - k) \(x + r) \(y)Z"
    }
}

/// The mark, a fossil pressed into a slip. The full drawing is for more than 24 points; the other is cut for 16 to 24.
public enum BlasFossil {
    /// On a square of 800 from (110, 102), y down.
    public static let box = CGRect(x: 110, y: 102, width: 800, height: 800)
    public static let full = BlasPath.path("""
    M343 279C341 233 380 209 463 192C499 184 524 203 533 231C549 282 583 269 615 266C642 263 660 277 671 303Q683 322 665 328L557 368\
    C526 380 511 394 515 417Q519 451 545 444L646 417Q666 411 672 429L680 453Q684 466 668 471L557 507C527 518 517 533 519 553\
    Q521 583 548 572L648 538Q667 532 674 550L681 574Q684 582 672 586L589 627C561 642 550 655 558 683C566 715 600 725 628 743\
    Q651 757 652 783Q660 808 630 803C562 801 523 785 373 793Q341 799 343 775C345 744 368 722 378 680C398 595 421 501 417 421\
    C414 378 400 356 381 343C355 326 344 303 343 279Z
    """)
    /// On a square of 16, y down.
    public static let smallBox = CGRect(x: 0, y: 0, width: 16, height: 16)
    public static let small = BlasPath.path("""
    M3.1 3.1C3.1 1.58 4.61 .78 6.4 .8C7.39 .82 7.83 1.6 8 2.18C8.57 3.42 9.63 2.94 10.76 2.86Q11.97 2.76 12.5 4.15L9 5.48\
    Q7.87 5.96 8.28 6.81Q8.42 7.21 9.07 7L12.05 6.13Q12.57 6.01 12.87 7.34L9.05 8.73Q8 9.14 8.35 10.09Q8.52 10.52 9.14 10.26\
    L12.05 9.37Q12.67 9.18 13 10.5L10.01 11.96Q8.98 12.5 9.51 13.16C9.97 13.74 11.76 13.9 12.01 14.76Q12.16 15.15 11.3 15.14\
    L3.7 15.03Q2.93 15.02 3.23 14.22C4.3 12.26 5.24 8.14 5.19 5.65C5.17 4.47 3.1 4.53 3.1 3.1Z
    """)

    /// The drawing for a square of this side.
    public static func drawing(side: CGFloat) -> (path: CGPath, box: CGRect) { side > 24 ? (full, box) : (small, smallBox) }

    /// It in the middle of a rectangle, as large as fits; `up` where y counts up.
    public static func path(in rect: CGRect, up: Bool = false) -> CGPath {
        let side = min(rect.width, rect.height), (path, box) = drawing(side: side), scale = side / box.width
        var place = CGAffineTransform(translationX: rect.midX, y: rect.midY).scaledBy(x: scale, y: up ? -scale : scale).translatedBy(x: -box.midX, y: -box.midY)
        return path.copy(using: &place) ?? path
    }
}
