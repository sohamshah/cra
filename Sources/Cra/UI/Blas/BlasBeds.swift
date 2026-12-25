import CraCore
import SwiftUI

/// Beds of rock as they show in a cutting, each with its own pattern: the ground of Settings' plates and of the member card.
/// The same seed always makes the same drawing.
struct BlasBeds: View {
    /// A bed and how much of the height it has. `isClay` fills it with the clay.
    struct Bed {
        let rock: BlasRock
        var share: CGFloat = 1
        var isClay = false
    }
    let beds: [Bed]
    var seed: UInt64 = 1
    var sag: CGFloat = 0
    var spacing: CGFloat = 1

    var body: some View {
        Canvas { context, size in
            let core = BlasCore(cutting: size.width, sag: sag), sum = beds.reduce(0) { $0 + $1.share }
            // The first bed starts over the frame and the last ends under it.
            let over: CGFloat = sag + 8, whole = size.height + over
            var top = -over
            for (i, bed) in beds.enumerated() {
                let next = i == beds.count - 1 ? size.height + 8 : top + whole * bed.share / sum, own = seed &+ UInt64(i) &* 7919
                let ceiling = core.contact(top, seed: own, rough: 3), floor = core.contact(next, seed: own &+ 7919, rough: 3)
                let shape = Path(BlasCore.bed(ceiling, floor))
                context.fill(shape, with: .color(.blas(bed.isClay ? .focalFill : bed.rock.ground)))
                var inside = context
                inside.clip(to: shape)
                let pattern = core.pattern(bed.rock, from: top, to: next, spacing: spacing, seed: own)
                let ink = GraphicsContext.Shading.color(bed.isClay ? .blas(.onFocal).opacity(BlasLook.Ink.edgeWeight) : .blas(.graphLine).opacity(BlasLook.Ink.engraving))
                inside.stroke(Path(pattern.lines), with: ink, lineWidth: 0.65)
                inside.fill(Path(pattern.dots), with: ink)
                if i > 0 { context.stroke(Path(BlasCore.line(ceiling)), with: .color(.blas(.ink)), lineWidth: 0.9) }
                top = next
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// A band across the top of a page: beds of rock, and on them a paper label with the page's name.
struct BlasPlateBand<Mark: View>: View {
    let title: String
    let beds: [BlasBeds.Bed]
    var seed: UInt64 = 1
    @ViewBuilder let mark: Mark

    var body: some View {
        BlasBeds(beds: beds, seed: seed)
            .frame(maxWidth: .infinity).frame(height: 118)
            .overlay(alignment: .leading) {
                HStack(spacing: 11) {
                    mark
                    Text(title).font(BlasType.slip(BlasLook.Size.name(title))).foregroundStyle(.blas(.ink)).lineLimit(1)
                }
                .padding(.horizontal, 18).frame(height: 66)
                .background(.blas(.paper)).overlay { Rectangle().strokeBorder(.blas(.ink), lineWidth: 1) }
                .padding(.leading, SettingsMetrics.paneInset)
            }
            .overlay(alignment: .bottom) { BlasRule() }
            .clipped()
            .accessibilityHidden(true)
    }
}
