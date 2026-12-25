import AppKit
import CraCore
import CraEngine
import SwiftUI

/// A slip laid over the foot of a page, about that page: it goes when the page does, when it is answered, or by itself.
final class BlasNotice: NSView {
    struct Action { let title: String; let run: @MainActor () -> Void }
    let title: String, detail: String, actions: [Action]
    private var host: NSHostingView<BlasNoticeFace>?
    private let face = Face()

    @MainActor @Observable fileprivate final class Face { var hovered = false }

    /// `stays`: seconds until it goes by itself, nil until it is answered.
    @discardableResult
    static func show(_ title: String, _ detail: String, _ actions: [Action], on browser: CraBrowser, stays: TimeInterval? = nil) -> BlasNotice {
        remove(from: browser)
        let view = BlasNotice(title, detail, actions), page = browser.containerView
        page.addSubview(view, positioned: .above, relativeTo: nil)
        view.place()
        view.enter()
        if let stays { view.leave(after: stays) }
        return view
    }
    static func shown(on browser: CraBrowser) -> BlasNotice? { browser.containerView.subviews.lazy.compactMap { $0 as? BlasNotice }.first }
    static func remove(from browser: CraBrowser) { shown(on: browser)?.removeFromSuperview() }

    private init(_ title: String, _ detail: String, _ actions: [Action]) {
        (self.title, self.detail, self.actions) = (title, detail, actions)
        super.init(frame: .zero)
        BlasHeld.note(self)
        let host = NSHostingView(rootView: BlasNoticeFace(title: title, detail: detail, actions: actions, face: face) { [weak self] in self?.leave() })
        host.sizingOptions = []
        host.safeAreaRegions = []
        addSubview(host)
        self.host = host
        autoresizingMask = [.width, .maxYMargin]
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Only the slip itself takes clicks; the page beside it keeps its own.
    override func hitTest(_ point: NSPoint) -> NSView? { host.map { $0.frame.contains(convert(point, from: superview)) } == true ? super.hitTest(point) : nil }
    override var mouseDownCanMoveWindow: Bool { false }
    override func resizeSubviews(withOldSize oldSize: NSSize) { place() }

    private func place() {
        guard let page = superview, let host else { return }
        let widest = min(BlasLook.notice, page.bounds.width - 32)
        guard widest > 120 else { return }
        let size = NSHostingController(rootView: host.rootView).sizeThatFits(in: CGSize(width: widest, height: 400))
        let foot = page.isFlipped ? page.bounds.height - size.height - 24 : 24
        autoresizingMask = page.isFlipped ? [.width, .minYMargin] : [.width, .maxYMargin]
        let frame = NSRect(x: 0, y: foot, width: page.bounds.width, height: size.height)
        if self.frame != frame { self.frame = frame }
        host.frame = NSRect(x: ((page.bounds.width - size.width) / 2).rounded(), y: 0, width: size.width, height: size.height)
    }

    private func enter() {
        alphaValue = 0
        NSAnimationContext.runAnimationGroup { $0.duration = Design.Motion.fade; animator().alphaValue = 1 }
    }
    func leave() {
        NSAnimationContext.runAnimationGroup({ $0.duration = Design.Motion.fade; animator().alphaValue = 0 }, completionHandler: { MainActor.assumeIsolated { self.removeFromSuperview() } })
    }
    /// Counted only while it can be seen, and not under the pointer.
    private func leave(after seconds: TimeInterval) {
        Task { [weak self] in
            var left = seconds
            while left > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard let self, self.superview != nil else { return }
                if self.window?.occlusionState.contains(.visible) == true, !self.isHiddenOrHasHiddenAncestor, !self.face.hovered { left -= 1 }
            }
            self?.leave()
        }
    }
}

private struct BlasNoticeFace: View {
    let title: String, detail: String, actions: [BlasNotice.Action]
    let face: BlasNotice.Face
    var close: () -> Void
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 13) { mark; words.fixedSize(); buttons.padding(.leading, 9); closing }
            VStack(alignment: .leading, spacing: 11) { HStack(alignment: .top, spacing: 13) { mark; words; Spacer(minLength: 0); closing }; buttons }
        }
        .padding(.horizontal, 15).padding(.vertical, 12)
        .foregroundStyle(.blas(.ink)).background(.blas(.canvas))
        .overlay { Rectangle().strokeBorder(.blas(.controlLine), lineWidth: 1) }
        .onHover { face.hovered = $0 }
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
    private var mark: some View { BlasFossilShape().fill(.blas(.accent)).frame(width: 20, height: 20).accessibilityHidden(true) }
    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(BlasType.slip(BlasLook.Size.place))
            Text(detail).font(.system(size: BlasLook.Size.note)).foregroundStyle(.blas(.muted)).fixedSize(horizontal: false, vertical: true)
        }
    }
    private var buttons: some View {
        HStack(spacing: 8) { ForEach(Array(actions.enumerated()), id: \.offset) { index, action in Button(action.title) { close(); action.run() }.buttonStyle(BlasButton(isMain: index == 0)) } }
    }
    private var closing: some View {
        Button(action: close) { Image(systemName: "xmark").font(.system(size: BlasLook.Size.label)).foregroundStyle(.blas(.muted)).frame(width: 22, height: 22).contentShape(Rectangle()) }
            .buttonStyle(.plain).help("Close").accessibilityLabel("Close")
    }
}
