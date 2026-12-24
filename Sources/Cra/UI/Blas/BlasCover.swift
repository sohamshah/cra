import CraCore
import SwiftUI

// The first launch in this fork's look: "Impression" (CraCore BlasOpening) plays once over the cover, then the cover's
// words come in beside the clay.

/// One moment of the opening. The two outlines never move: only light, opacity and how far the clay has come do.
@MainActor
enum BlasOpeningDrawing {
    static func draw(_ frame: BlasOpening.Frame, in rect: CGRect, _ context: GraphicsContext, dark: Bool) {
        guard let art = BlasPicture.lockup, let first = art.parts.first else { return }
        func tone(_ tone: BlasLook.Tone) -> Color { Color(hex: tone.hex(dark: dark)) }
        let colors = BlasOpening.Colors.of(dark: dark), stage = BlasOpening.stage, fit = min(rect.width / stage.width, rect.height / stage.height)
        var stageContext = context
        stageContext.translateBy(x: rect.midX - stage.width * fit / 2, y: rect.midY - stage.height * fit / 2)
        stageContext.scaleBy(x: fit, y: fit)
        let place = CGAffineTransform(translationX: BlasOpening.lockup.origin.x, y: BlasOpening.lockup.origin.y).scaledBy(x: BlasOpening.lockup.scale, y: BlasOpening.lockup.scale)
        let fossil = Path(first.path).applying(place)

        /// Its colour from `from` to `to` about a line leaning as the light does.
        func band(_ stops: [Gradient.Stop], at x: Double, from: Double, to: Double) -> GraphicsContext.Shading {
            // A line of 15 degrees off the upright: the gradient runs across it.
            let lean = tan(15 * Double.pi / 180), across = CGPoint(x: 1 / (1 + lean * lean), y: lean / (1 + lean * lean))
            return .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: x + from * across.x, y: stage.height / 2 + from * across.y),
                                   endPoint: CGPoint(x: x + to * across.x, y: stage.height / 2 + to * across.y))
        }
        let whole = Path(CGRect(origin: .zero, size: stage)), light: [Gradient.Stop] = [.init(color: .clear, location: 0), .init(color: .black, location: 0.46), .init(color: .clear, location: 1)]

        if !frame.isSettled {
            var field = stageContext
            field.clipToLayer { mask in
                mask.scaleBy(x: 1, y: 145 / 173)
                let middle = CGPoint(x: 269, y: 224 * 173 / 145)
                mask.fill(Path(CGRect(x: 0, y: 0, width: stage.width, height: stage.height * 173 / 145)),
                          with: .radialGradient(Gradient(colors: [.black, .clear]), center: middle, startRadius: 0, endRadius: 173))
            }
            let beam = Color(hex: colors.beam)
            field.fill(whole, with: band([.init(color: beam.opacity(0), location: 0), .init(color: beam.opacity(0.27 * frame.beam), location: 0.46), .init(color: beam.opacity(0), location: 1)],
                                         at: frame.lightX, from: -57, to: 66))
            stageContext.fill(fossil.offsetBy(dx: 1.85, dy: 2.05), with: .color(Color(hex: colors.rim).opacity(frame.edges)))
            stageContext.fill(fossil.offsetBy(dx: -1.4, dy: -1.75), with: .color(Color(hex: colors.cut).opacity(frame.edges)))
            stageContext.fill(fossil, with: .color(tone(.canvas)))
            stageContext.fill(fossil, with: .color(Color(hex: colors.relief).opacity(frame.relief)))
        }
        var clay = stageContext
        if !frame.isSettled {
            clay.clipToLayer { mask in mask.fill(whole, with: band([.init(color: .black, location: 0), .init(color: .clear, location: 1)], at: frame.clayX, from: -13, to: 13)) }
        }
        clay.fill(fossil, with: .color(tone(.accent)))
        if frame.glint > 0 {
            var edge = stageContext
            edge.clipToLayer(opacity: frame.glint) { mask in mask.fill(whole, with: band(light, at: frame.lightX, from: -57, to: 66)) }
            edge.stroke(fossil, with: .color(Color(hex: colors.glint)), lineWidth: 1.1)
        }
        for letter in art.parts.dropFirst() { stageContext.fill(Path(letter.path).applying(place), with: .color(tone(.ink)), style: .init(eoFill: true)) }
    }
}

/// The cover's words, in place of Cra's.
struct BlasCoverWords: View {
    let c: ImportColors
    @Environment(\.coverReveal) private var reveal
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            BlasDrawing(art: BlasPicture.lockup, tone: .ink).frame(width: 164).opacity(reveal.mark)
                .accessibilityHidden(false).accessibilityLabel(ForkIdentity.name)
            // Each on its own, so they can stand closer than the letters' own line.
            VStack(alignment: .leading, spacing: -5) { Text("\(ForkIdentity.name) remembers"); Text("what you read") }
                .importTitle(42).foregroundStyle(c.title).fixedSize().padding(.top, 12).accessibilityElement(children: .combine).coverReveal(reveal.title)
            Text("Browse with a sidebar of spaces and pinned tabs. The pages you read, and the links between them, are recorded on this Mac.")
                .font(.system(size: BlasLook.Size.intro)).lineSpacing(3).foregroundStyle(c.body).fixedSize(horizontal: false, vertical: true).frame(width: 390, alignment: .leading).coverReveal(reveal.body)
        }
    }
}

/// Beside them, the fossil in its clay over the engraved ground; on the page after, the ground alone.
struct BlasCoverArt: View {
    let isWhole: Bool

    /// The colours the panel's soft fields are painted in.
    static func ground(dark: Bool) -> [String] { dark ? ["#4A2A1D", "#2B231D"] : ["#E3C7AE", "#E8DDCD"] }

    var body: some View {
        ZStack {
            BlasDrawing(art: BlasPicture.atlas, tone: .engraving, covers: true).opacity(BlasLook.Ink.engraving)
            if isWhole, let clay = BlasPicture.clay {
                Image(nsImage: clay).resizable().interpolation(.high).aspectRatio(contentMode: .fit).frame(width: 372).offset(x: 22).accessibilityHidden(true)
            }
        }
        .frame(width: 477, height: 544).clipped()
    }
}
