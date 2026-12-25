import AppKit
import CraCore

/// The command bar in the look of Blas: a catalogue slip laid over the page. The signs stand in a column of their own, a
/// thin rule beside it and one between the rows, the mark at its head, and clay on the row Return opens. The rows stay at
/// Arc's pitch, so nothing that moves or counts them changes.
@MainActor
enum CommandBarSlip {
    static let isOn = ForkIdentity.wearsItsLook
    /// The column of signs, and where the words begin.
    static func column(compact: Bool) -> CGFloat { compact ? 44 : 56 }
    static func words(compact: Bool) -> CGFloat { column(compact: compact) + (compact ? 10 : 14) }
    /// The mark in the bar before anything is typed.
    static let mark = BlasMark.image(side: 24)
    /// Laid closer to the page than Arc's pane of glass.
    static let shadow: (opacity: Float, radius: CGFloat, drop: CGFloat) = (0.34, 24, 12)

    static func line(_ width: CGFloat, _ tone: BlasLook.Tone, of view: NSView) {
        view.layer?.borderWidth = width
        view.layer?.borderColor = NSColor.blas(tone).cgColor
    }

    /// The slip's foot: the ticks of a rule, and in clay how far down a list longer than the slip one is.
    final class Foot: NSView {
        var part: ClosedRange<CGFloat>? { didSet { if part != oldValue { needsDisplay = true } } }
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func draw(_ dirtyRect: NSRect) {
            let step: CGFloat = 4, count = Int(bounds.width / step)
            for i in 0...max(0, count) {
                let at = CGFloat(i) / CGFloat(max(1, count)), isIn = part?.contains(at) ?? false
                NSColor.blas(isIn ? .accent : .controlLine).setFill()
                let long = i % 4 == 0
                NSRect(x: CGFloat(i) * step, y: bounds.height - (long ? 7 : 3), width: 1, height: long ? 7 : 3).fill()
            }
        }
    }
}
