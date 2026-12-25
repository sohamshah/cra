import AppKit
import BlasKit
import CraCore
import SwiftUI

// How a layer opens: the core comes apart at it. It keeps its own size, so it still says how much was read; what lies under
// it slides down, its round faces come into view, and its contents are uncovered beside it. While you read them the layer
// stays in view.

/// One layer's own opening. Each row reads only its own, so a frame redraws one row and none of the core's drawings.
@MainActor @Observable
final class BlasUnfold {
    /// How far it is open, and how far the clay has come over it, 0 to 1.
    fileprivate(set) var part = 0.0
    fileprivate(set) var clay = 0.0
    /// Out of the core, or on its way: what the drawings depend on, which changes twice and not at every frame.
    fileprivate(set) var isOut = false
    fileprivate(set) var contents: LayerContents?
    @ObservationIgnored fileprivate var opening = BlasSettle(pace: BlasUnfolding.pace)
    @ObservationIgnored fileprivate var tint = BlasSettle(pace: BlasUnfolding.pace * 1.5)
    /// Closed, and whole with its contents, in points.
    @ObservationIgnored fileprivate var closed: CGFloat = 0
    @ObservationIgnored fileprivate(set) var open: CGFloat = 0
    fileprivate var height: CGFloat { closed + max(0, open - closed) * part }
}

/// Moves the layers of a view, and its scroll view with them: the layer that was clicked stays under the pointer, or glides
/// up when its contents need the room, while another closes over it.
@MainActor
final class BlasUnfolding {
    /// Open in about half a second.
    nonisolated static let pace = 15 * (ProcessInfo.processInfo.environment["CRA_BLAS_PACE"].flatMap(Double.init) ?? 1)
    /// Between the layer and the core over it, and under it: room for both round faces.
    static func gap(_ core: BlasCore) -> CGFloat { core.sag * 2 + 10 }
    /// How far from the top of the view a layer stays.
    static let margin: CGFloat = 56
    static let head: CGFloat = 62

    private var layers: [Date: BlasUnfold] = [:]
    /// The rows as they lie, with the room after each (weeks without a page).
    private var rows: [(id: Date, height: CGFloat, after: CGFloat)] = []
    private var waiting: Date?
    private var hold: (id: Date, from: CGFloat, to: CGFloat, start: Double)?
    private var total: CGFloat = 0
    private weak var ground: NSView?
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    /// For the tests: how long the frames of the last opening took to come.
    private(set) var frames: [Double] = []
    static weak var latest: BlasUnfolding?
    static let pressed = Notification.Name("BlasLayerPressed")

    func layer(_ id: Date) -> BlasUnfold {
        if let known = layers[id] { return known }
        let made = BlasUnfold()
        layers[id] = made
        return made
    }
    func lay(_ rows: [(id: Date, height: CGFloat, after: CGFloat)]) {
        self.rows = rows
        for row in rows { layer(row.id).closed = row.height }
    }
    func stand(on view: NSView) { ground = view; Self.latest = self }
    func forget() { link?.invalidate(); link = nil; layers = [:]; (waiting, hold) = (nil, nil) }

    /// The clay comes at once, before what is in the layer is known. `isThere`: it opens with the view, so nothing moves.
    func press(_ id: Date, isThere: Bool) {
        let layer = layer(id)
        layer.isOut = true
        if isThere || ReduceMotion.isOn { layer.tint.jump(to: 1); layer.clay = 1 } else { layer.tint.go(to: 1); run() }
    }
    func fill(_ id: Date, _ contents: LayerContents, isThere: Bool) {
        let layer = layer(id), isLaid = layer.contents != nil
        layer.contents = contents
        if isThere || ReduceMotion.isOn { layer.opening.jump(to: 1); layer.part = 1; close(except: id); return }
        // It is laid out first, still closed, and starts when its height is known. One that was closing turns back.
        if layer.opening.target == 0 { if isLaid { begin(id, to: 1) } else { waiting = id } }
    }
    /// What a row with its contents wants to be, as the view has measured it.
    func measured(_ id: Date, _ height: CGFloat) {
        let layer = layer(id)
        guard layer.contents != nil else { return }
        layer.open = height
        guard waiting == id else { return }
        waiting = nil
        begin(id, to: 1)
    }
    func close(except id: Date? = nil) {
        for (other, layer) in layers where other != id && (layer.isOut || layer.part > 0) {
            if ReduceMotion.isOn || id != nil && layers[id!]?.part == 1 { put(layer, back: true) } else if id == nil { begin(other, to: 0) } else { send(layer, to: 0) }
        }
        if waiting != id { waiting = nil }
    }

    private func send(_ layer: BlasUnfold, to target: Double) {
        layer.opening.go(to: target)
        layer.tint.go(to: target)
        run()
    }
    private func put(_ layer: BlasUnfold, back: Bool) {
        layer.opening.jump(to: 0); layer.tint.jump(to: 0)
        (layer.part, layer.clay, layer.isOut, layer.contents) = (0, 0, false, nil)
    }

    private func begin(_ id: Date, to target: Double) {
        let layer = layer(id)
        if target == 1 { close(except: id) }
        if let scroll, let top = top(of: id) {
            let from = top - scroll.contentView.bounds.minY, room = scroll.contentView.bounds.height
            // Open, as much of it as there is room for. Closed, wherever it is that the eye finds it again.
            let to = target == 1 ? max(Self.margin, min(from, room - layer.open - Self.margin)) : max(Self.margin, from)
            total = (scroll.documentView?.frame.height ?? 0) - extra
            hold = (id, from, to, layer.part)
        }
        send(layer, to: target)
    }

    // MARK: Frames

    private func run() {
        guard link == nil, let ground, ground.window != nil else {
            // Not on a screen: there is nothing to see move.
            if link == nil { for layer in layers.values { finish(layer) } }
            return
        }
        (last, frames) = (0, [])
        let made = ground.displayLink(target: self, selector: #selector(step))
        made.add(to: .main, forMode: .common)
        link = made
    }
    private func finish(_ layer: BlasUnfold) {
        layer.opening.jump(to: layer.opening.target); layer.tint.jump(to: layer.tint.target)
        (layer.part, layer.clay) = (layer.opening.value, layer.tint.value)
        if layer.part == 0, layer.clay == 0 { put(layer, back: true) }
    }

    @objc private func step(_ link: CADisplayLink) {
        // A frame that came late moves it no further than two would have.
        let passed = last == 0 ? link.duration : link.timestamp - last
        if last > 0 { frames.append(passed) }
        last = link.timestamp
        var moves = false
        for (id, layer) in layers where !layer.opening.isAtRest || !layer.tint.isAtRest {
            layer.opening.step(min(passed, 1 / 30)); layer.tint.step(min(passed, 1 / 30))
            if layer.part != layer.opening.value { layer.part = layer.opening.value }
            if layer.clay != layer.tint.value { layer.clay = layer.tint.value }
            if layer.opening.isAtRest, layer.tint.isAtRest { if layer.part == 0, waiting != id, layer.clay == 0 { put(layer, back: true) } } else { moves = true }
        }
        follow()
        if !moves { link.invalidate(); self.link = nil; hold = nil }
    }

    /// The scroll view goes with the layer that is held, in the frame in which the rows move.
    private func follow() {
        guard let hold, let scroll, let top = top(of: hold.id) else { return }
        let layer = layer(hold.id), way = layer.opening.target - hold.start
        let gone = way == 0 ? 1 : (layer.part - hold.start) / way
        let clip = scroll.contentView, most = max(0, total + extra - clip.bounds.height)
        let at = CGPoint(x: clip.bounds.minX, y: min(most, max(0, top - hold.from - (hold.to - hold.from) * gone)))
        if abs(at.y - clip.bounds.minY) > 0.01 { clip.scroll(to: at); scroll.reflectScrolledClipView(clip) }
    }
    /// The fingers have it now.
    @objc fileprivate func letGo() { hold = nil }

    private var scroll: NSScrollView? { ground?.enclosingScrollView }
    private var extra: CGFloat { rows.reduce(0) { sum, row in sum + (layers[row.id].map { $0.height - $0.closed } ?? 0) } }
    /// Where a row begins in all that can be scrolled.
    private func top(of id: Date) -> CGFloat? {
        guard let ground, let document = scroll?.documentView, let index = rows.firstIndex(where: { $0.id == id }) else { return nil }
        let place = ground.convert(ground.bounds, to: document)
        return (document.isFlipped ? place.minY : document.bounds.height - place.maxY)
            + rows[..<index].reduce(0) { $0 + (layers[$1.id]?.height ?? $1.height) + $1.after }
    }
    /// `cra://debug?blas=unfolded`: what is open and how it moved.
    var readout: String {
        let open = layers.values.filter(\.isOut), slow = frames.max() ?? 0
        return "open=\(open.count) moving=\(link == nil ? 0 : 1) part=\(String(format: "%.2f", open.map(\.part).max() ?? 0)) frames=\(frames.count) slowest=\(Int((slow * 1000).rounded()))"
    }
    func row(_ index: Int) -> Date? { rows.indices.contains(index) ? rows[index].id : nil }
}

/// Lies under the rows: it knows where they are in the scroll view, and its screen gives the frames.
struct BlasUnfoldGround: NSViewRepresentable {
    let unfolding: BlasUnfolding
    func makeNSView(context: Context) -> Ground { let view = Ground(); view.unfolding = unfolding; unfolding.stand(on: view); return view }
    func updateNSView(_ view: Ground, context: Context) {}
    static func dismantleNSView(_ view: Ground, coordinator: ()) { view.unfolding?.forget() }

    final class Ground: NSView {
        weak var unfolding: BlasUnfolding?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            if let scroll = enclosingScrollView { NotificationCenter.default.addObserver(self, selector: #selector(touched), name: NSScrollView.willStartLiveScrollNotification, object: scroll) }
        }
        @objc private func touched() { unfolding?.letGo() }
    }
}

// MARK: What moves

/// A row's height on its way from closed to open. Open, it is as high as it is.
struct BlasUnfoldingHeight: ViewModifier {
    let layer: BlasUnfold
    let closed: CGFloat
    let measured: (CGFloat) -> Void
    func body(content: Content) -> some View {
        content.fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured($0) }
            .frame(height: layer.part >= 1 ? nil : max(closed, closed + (layer.open - closed) * layer.part), alignment: .top)
            .frame(minHeight: closed, alignment: .top)
            .clipped()
    }
}

/// A part of the contents: it comes a little after the one before it, from a little lower.
struct BlasUncovered: ViewModifier {
    let layer: BlasUnfold
    let turn: Int
    func body(content: Content) -> some View {
        let from = min(0.5, 0.16 + 0.09 * Double(turn)), shown = min(1, max(0, (layer.part - from) / (1 - from) * 1.25))
        content.opacity(shown).offset(y: ReduceMotion.isOn ? 0 : 12 * (1 - shown))
    }
}

/// One thing in the place of another as the layer opens.
struct BlasTurned: ViewModifier {
    let layer: BlasUnfold
    let whenOpen: Bool
    func body(content: Content) -> some View {
        let part = min(1, layer.part * 2.2)
        content.opacity(whenOpen ? max(0, part * 2 - 1) : max(0, 1 - part * 2))
    }
}

/// Out of the core by `gap`, and then in view as long as its row is.
struct BlasStays: ViewModifier {
    let layer: BlasUnfold
    let gap: CGFloat
    let height: CGFloat
    func body(content: Content) -> some View {
        let part = layer.part, room = max(gap, layer.open - height - gap), margin = BlasUnfolding.margin, gap = gap
        content.visualEffect { view, place in
            view.offset(y: part == 0 ? 0 : part * min(room, max(gap, margin - place.frame(in: .scrollView).minY)))
        }
    }
}

/// The clay comes over the layer from the left, leaning, as the light does in the opening.
struct BlasClayed: ViewModifier {
    let layer: BlasUnfold
    func body(content: Content) -> some View {
        content.mask { Wash(part: layer.clay).padding(.vertical, -40) }
    }
    private struct Wash: Shape {
        let part: Double
        nonisolated func path(in rect: CGRect) -> Path {
            let lean = min(60, rect.height * 0.27), edge = rect.minX - lean + (rect.width + lean * 2) * part
            return Path { path in
                path.addLines([CGPoint(x: rect.minX - lean, y: rect.minY), CGPoint(x: edge + lean, y: rect.minY), CGPoint(x: edge - lean, y: rect.maxY), CGPoint(x: rect.minX - lean, y: rect.maxY)])
                path.closeSubpath()
            }
        }
    }
}
