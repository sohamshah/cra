import AppKit
import CraCore

/// A sheet of the look's paper for AppKit's views, in the light or the dark of where it lies.
final class BlasPaper: NSView {
    var tone: BlasLook.Tone { didSet { needsDisplay = true } }
    var edge: BlasLook.Tone? { didSet { needsDisplay = true } }

    init(_ tone: BlasLook.Tone = .paper, edge: BlasLook.Tone? = nil) {
        (self.tone, self.edge) = (tone, edge)
        super.init(frame: .zero)
        wantsLayer = true
        autoresizingMask = [.width, .height]
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.blas(tone).cgColor
            layer?.borderColor = edge.map { NSColor.blas($0).cgColor }
        }
        layer?.borderWidth = edge == nil ? 0 : 1
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Under all that `view` shows, once.
    static func lay(under view: NSView, _ tone: BlasLook.Tone = .paper, edge: BlasLook.Tone? = nil) {
        guard !view.subviews.contains(where: { $0 is BlasPaper }) else { return }
        let paper = BlasPaper(tone, edge: edge)
        paper.frame = view.bounds
        view.addSubview(paper, positioned: .below, relativeTo: view.subviews.first)
    }
}

/// The Mac's popovers, whoever opens them, on paper: behind their frame, so the arrow is of it too.
@MainActor
enum BlasPopovers {
    static func dress() {
        for name in [NSPopover.willShowNotification, NSPopover.didShowNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { note in
                MainActor.assumeIsolated {
                    guard let popover = note.object as? NSPopover else { return }
                    let lay = { if let frame = popover.contentViewController?.view.window?.contentView?.superview { BlasPaper.lay(under: frame) } }
                    lay()
                    DispatchQueue.main.async(execute: lay)
                }
            }
        }
    }
}
