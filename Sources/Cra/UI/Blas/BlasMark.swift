import AppKit
import CraCore
import SwiftUI

/// Blas's mark, the fossil (CraCore BlasFossil). Every image is a template: what draws it gives it the ink or the bone that
/// reads on its own ground, a sidebar in a space's colour as well as a page.
enum BlasMark {
    /// For a tab, a row and a panel's head.
    static let icon = image(side: 16)

    static func image(side: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { box in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            // By the image's own size, not by the pixels it is asked for: a tab's mark stays the one cut for tabs.
            let (path, from) = BlasFossil.drawing(side: side), scale = min(box.width, box.height) / from.width
            context.translateBy(x: box.midX, y: box.midY)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -from.midX, y: -from.midY)
            context.addPath(path)
            context.setFillColor(.black)
            context.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = ForkIdentity.name
        return image
    }
}

/// The mark as a shape, for the views drawn in SwiftUI.
struct BlasFossilShape: Shape {
    func path(in rect: CGRect) -> Path { Path(BlasFossil.path(in: rect)) }
}

/// Cra's own places for its mark, where this fork's goes instead (ForkIdentity.wearsItsLook).
@MainActor
enum BlasDress {
    static func putOn() {
        guard ForkIdentity.wearsItsLook else { return }
        BrandMark.own = { size in AnyView(BlasBrandMark(size: size)) }
        BlasPopovers.dress()
    }
}

/// In a dialog or on a card the mark is flat. From a poster's size up it shows what it is made of.
private struct BlasBrandMark: View {
    let size: CGFloat
    var body: some View {
        Group {
            if size >= BlasLook.Size.clayFrom, let clay = BlasPicture.clay { Image(nsImage: clay).resizable().interpolation(.high).aspectRatio(contentMode: .fit) }
            else { BlasFossilShape().fill(Color.blas(.accent)) }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(ForkIdentity.name)
    }
}
