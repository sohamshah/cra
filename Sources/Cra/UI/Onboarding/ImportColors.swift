import SwiftUI

/// The import window's colours, from Dia 1.54's asset catalogs (see ImportMetrics).
struct ImportColors {
    let dark: Bool
    /// This fork's chalk and kiln in place of white and black.
    private static let isOwn = ForkIdentity.wearsItsLook
    private func own(_ tone: BlasLook.Tone) -> Color { Color(hex: tone.hex(dark: dark)) }
    private var base: Color { Self.isOwn ? own(.ink) : dark ? .white : .black }
    var background: Color { Self.isOwn ? own(.canvas) : dark ? .black : .white }
    /// RebrandAppTitleText
    var title: Color { Self.isOwn ? own(.ink) : base.opacity(0.85) }
    /// RebrandBodyText
    var body: Color { Self.isOwn ? own(.muted) : base.opacity(0.55) }
    var ink: Color { base }
    /// Browser card hairline: #5E5E5E / #9D9D9D over black.
    var cardBorder: Color { base.opacity(dark ? 0.37 : 0.14) }
    var cardBorderSelected: Color { base.opacity(dark ? 0.62 : 0.42) }
    /// BrowserItemBackground (hover)
    var cardHover: Color { base.opacity(dark ? 0.04 : 0.04) }
    /// Radio ring: #505050 over black.
    var radioRing: Color { base.opacity(dark ? 0.31 : 0.22) }
    /// RebrandRowBackground / RebrandRowBorder
    var rowFill: Color { base.opacity(dark ? 0.08 : 0.015) }
    var rowFillHover: Color { base.opacity(dark ? 0.11 : 0.04) }
    var rowBorder: Color { base.opacity(dark ? 0.16 : 0.08) }
    /// ImportSelectionCaption
    var caption: Color { Self.isOwn ? own(.muted) : base.opacity(dark ? 0.4 : 0.3) }
    /// ButtonPrimaryBackground: #E0E0E0 over black.
    var primaryFill: Color { Self.isOwn ? own(.ink) : dark ? Color(white: 0.878) : .black.opacity(0.85) }
    var primaryFillHover: Color { Self.isOwn ? own(.ink).opacity(0.88) : dark ? Color(white: 0.92) : .black.opacity(0.9) }
    var primaryText: Color { Self.isOwn ? own(.canvas) : dark ? .black : .white }
    var primaryTextDisabled: Color { Self.isOwn ? own(.canvas).opacity(0.5) : dark ? Color(white: 0.5) : .white.opacity(0.5) }
    /// ButtonDefaultBackground
    var secondaryFill: Color { base.opacity(dark ? 0.08 : 0.08) }
    var secondaryFillHover: Color { base.opacity(dark ? 0.1 : 0.1) }
    /// ImportProgressItemBorder
    var tileBorder: Color { base.opacity(dark ? 0.1 : 0.1) }
    /// LoadingSubtitle
    var loading: Color { Self.isOwn ? own(.muted) : base.opacity(dark ? 0.4 : 0.3) }
}

extension View {
    /// A step's title: Dia's serif, or this fork's own letters, a little smaller as they are wider and heavier.
    @ViewBuilder func importTitle(_ size: CGFloat, tracking: CGFloat = -0.6) -> some View {
        if ForkIdentity.wearsItsLook { font(BlasType.slip(size * 0.9)) } else { font(.system(size: size, weight: .regular, design: .serif)).tracking(tracking) }
    }
}
