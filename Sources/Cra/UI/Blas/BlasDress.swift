import AppKit
import CraCore
import SwiftUI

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
