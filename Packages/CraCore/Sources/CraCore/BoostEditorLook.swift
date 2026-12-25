import Foundation

/// The Boost editor's colours and how its panel moves, measured on Victor's Arc 1.176 (1 Dec 2026, a 2x capture of the
/// editor at rest and with the pointer resting on each control; GitHub #1045). Cra's buttons didn't change under the
/// pointer and its panel stayed where it opened.
public enum BoostEditorLook {
    /// An sRGB colour, 0…255.
    public struct Shade: Equatable, Sendable {
        public var r, g, b: Int
        public init(_ r: Int, _ g: Int, _ b: Int) { (self.r, self.g, self.b) = (r, g, b) }
        /// `tone` where the app wears its look, on the light ground the editor always has.
        func or(_ tone: BlasLook.Tone) -> Shade {
            guard ForkIdentity.wearsItsLook else { return self }
            let c = BlasLook.rgb(tone, dark: false)
            return Shade(Int((c.r * 255).rounded()), Int((c.g * 255).rounded()), Int((c.b * 255).rounded()))
        }
    }

    /// The panel below the header, and the header's band.
    public static let panel = Shade(253, 253, 255).or(.paper)
    public static let header = Shade(245, 245, 247).or(.surface)
    /// The grey buttons (Invert lightness, Advanced color controls, Reset, Size, Case, Zap, Code), and under the pointer.
    public static let button = Shade(235, 235, 237).or(.surface)
    public static let buttonHover = Shade(223, 223, 224).or(.hover)
    /// Done's ✕, and under the pointer.
    public static let done = Shade(171, 171, 172).or(.muted)
    public static let doneHover = Shade(147, 147, 148).or(.ink)
    /// The card the fonts lie on, and what Blas shows a changed size in.
    public static let fonts = Shade(255, 255, 255).or(.canvas)
    public static let changed = Shade(255, 160, 18).or(.focalFill)
    /// A font cell: the picked one sits on a grey disc, the one under the pointer on a lighter one; its glyph stays grey.
    public static let fontPicked = Shade(217, 217, 217).or(.rule)
    public static let fontHover = Shade(236, 236, 236).or(.surface)

    /// A grey button's fill: the picked state's own ink wins, then the pointer.
    public static func buttonFill(hovered: Bool) -> Shade { hovered ? buttonHover : button }
    public static func fontDisc(picked: Bool, hovered: Bool) -> Shade? { picked ? fontPicked : hovered ? fontHover : nil }

    /// Arc's panel moves with a drag that starts anywhere a control isn't (its header or its background), and opens at
    /// its usual place again next time: it doesn't remember where it was moved.
    public static let movableByBackground = true
    public static let remembersPosition = false
}
