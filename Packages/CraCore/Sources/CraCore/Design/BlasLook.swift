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
