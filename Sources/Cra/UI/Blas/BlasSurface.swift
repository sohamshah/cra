import AppKit
import Observation
import SwiftUI

/// How new what a memory view shows is. It follows the graph only while somebody can see the view: a tab left on the
/// graph would otherwise draw it up again every few seconds, all day, for nobody.
@MainActor @Observable
final class BlasFreshness {
    private(set) var revision = 0
    /// The address of the page in front, for the panel beside it.
    private(set) var front = ""
    @ObservationIgnored fileprivate(set) weak var view: NSView?

    init() { (revision, front) = (BlasService.shared.revision, BlasService.shared.front) }
}

extension BlasFreshness {
    private var isSeen: Bool {
        guard let view, let window = view.window, !view.isHiddenOrHasHiddenAncestor else { return false }
        return window.occlusionState.contains(.visible) || BlasService.isBackgroundTest
    }

    func refresh() {
        guard isSeen else { return }
        let service = BlasService.shared
        if revision != service.revision { revision = service.revision }
        if front != service.front { front = service.front }
    }
}

/// Holds one of the memory's SwiftUI views in the window, and tells its freshness when it comes into sight.
final class BlasSurface: NSView {
    let freshness = BlasFreshness()
    private var host: NSView?

    init(frame: NSRect = .zero, _ content: some View) {
        super.init(frame: frame)
        freshness.view = self
        BlasService.shared.follow(freshness)
        BlasHeld.note(self)
        let host = NSHostingView(rootView: content.environment(freshness))
        // What holds this decides the size; the view's own wishes must not push the window about.
        host.sizingOptions = []
        // The window's title bar lies over the sidebar, not over the page.
        host.safeAreaRegions = []
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        autoresizesSubviews = true
        addSubview(host)
        self.host = host
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Lets go of the view and all it holds.
    func empty() { host?.removeFromSuperview(); host = nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        guard let window else { return }
        NotificationCenter.default.addObserver(self, selector: #selector(sightChanged), name: NSWindow.didChangeOcclusionStateNotification, object: window)
        freshness.refresh()
    }
    override func viewDidUnhide() { super.viewDidUnhide(); freshness.refresh() }
    @objc private func sightChanged() { freshness.refresh() }
}

/// The memory's own objects that are still in memory, by type: a scenario closes everything and counts them.
@MainActor
enum BlasHeld {
    private static let objects = NSHashTable<AnyObject>.weakObjects()
    static func note(_ object: AnyObject) { objects.add(object) }

    private static let windows = NSHashTable<NSWindow>.weakObjects()
    /// Remembers the browser windows there are now, to be counted once they are closed.
    static func watchWindows() {
        for window in NSApp.windows where window is CraWindow { windows.add(window) }
    }
    /// How many of them are closed and still in memory. AppKit lets go of a closed window at its next event, which a copy
    /// in the background may never get: one is sent first.
    static func closedWindows(_ answer: @escaping @MainActor (Int) -> Void) {
        if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                          context: nil, subtype: 0, data1: 0, data2: 0) { NSApp.postEvent(event, atStart: false) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { answer(windows.allObjects.count { $0.windowController == nil }) }
    }

    static var count: [String: Int] { Dictionary(grouping: objects.allObjects) { String(describing: type(of: $0)) }.mapValues(\.count) }
}
