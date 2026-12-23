import AppKit
import CraEngine
import BlasKit
import Observation
import SwiftUI

/// Where a Blas tab is, and where it has been.
@MainActor @Observable
final class BlasNavigator {
    private(set) var address: BlasAddress
    private(set) var back: [BlasAddress] = []
    private(set) var forward: [BlasAddress] = []
    let conversation = BlasConversation(usesPage: false)
    @ObservationIgnored var moved: () -> Void = {}

    init(_ address: BlasAddress) { self.address = address }

    func go(_ next: BlasAddress, replacing: Bool = false) {
        guard next != address else { return }
        if !replacing { back.append(address); forward = [] }
        address = next
        moved()
    }
    func goBack() { guard let last = back.popLast() else { return }; forward.append(address); address = last; moved() }
    func goForward() { guard let next = forward.popLast() else { return }; back.append(address); address = next; moved() }

    var title: String {
        switch address.page {
        case .today: ForkIdentity.memory
        case .search: address.query.isEmpty ? "Search" : "\(address.query) – Search"
        case .ask: "Ask"
        case .graph: "Graph"
        case .names: "People & Topics"
        case .name, .page: heading.isEmpty ? ForkIdentity.memory : heading
        case .notes: "Notes"
        case .later: "Later"
        case .settings: "Memory Settings"
        }
    }
    /// The name of the page or person shown, once it is read.
    var heading = "" { didSet { if heading != oldValue { moved() } } }
}

/// Blas's own pages in a tab, drawn natively, as an Easel's canvas is (EaselBrowser).
final class BlasBrowser: CraBrowser, NativePage {
    nonisolated func owns(_ url: String) -> Bool { BlasAddress.matches(url) }

    private let container: NSView
    private let navigator: BlasNavigator
    var debugNavigator: BlasNavigator { navigator }
    private var closed = false

    override init(frame: NSRect, url: String?, delegate: CraBrowserDelegate?, incognito: Bool, profilePath: String?) {
        container = NSView(frame: frame)
        navigator = MainActor.assumeIsolated { BlasNavigator(url.flatMap(BlasAddress.init) ?? BlasAddress(.today)) }
        super.init()
        self.delegate = delegate
        MainActor.assumeIsolated {
            container.autoresizesSubviews = true
            let host = NSHostingView(rootView: BlasRootView(navigator: navigator))
            // The tab's card decides the size; the view's own wishes must not push the window about.
            host.sizingOptions = []
            // The window's title bar lies over the sidebar, not over the page.
            host.safeAreaRegions = []
            host.frame = container.bounds
            host.autoresizingMask = [.width, .height]
            container.addSubview(host)
            navigator.moved = { [weak self] in self?.report() }
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.closed else { return }
            self.report()
            self.delegate?.browser?(self, didChangeCommittedLoad: true)
            self.delegate?.browser(self, didFinishLoadingURL: self.currentURL, title: self.currentTitle, statusCode: 200)
            self.delegate?.browser(self, didLoadFavicon: BlasMark.icon, forURL: BlasAddress(.today).url)
            self.probeBackgroundColor()
        }
    }
    override convenience init(frame: NSRect, url: String?, delegate: CraBrowserDelegate?) {
        self.init(frame: frame, url: url, delegate: delegate, incognito: false, profilePath: nil)
    }
    override convenience init(frame: NSRect, url: String?, delegate: CraBrowserDelegate?, incognito: Bool) {
        self.init(frame: frame, url: url, delegate: delegate, incognito: incognito, profilePath: nil)
    }

    private func report() {
        guard !closed else { return }
        delegate?.browser(self, didChangeURL: currentURL)
        delegate?.browser(self, didChangeTitle: currentTitle)
        delegate?.browser(self, didChangeLoading: false, canGoBack: canGoBack, canGoForward: canGoForward)
    }

    override var containerView: NSView { container }
    override var hostWindow: NSWindow? { nil }
    override var currentURL: String {
        MainActor.assumeIsolated {
            // The pass is for one opening: left in the tab's saved address it would ask again at the next launch.
            var address = navigator.address
            address.pass = ""
            return address.url
        }
    }
    override var currentTitle: String { MainActor.assumeIsolated { navigator.title } }
    override var isLoading: Bool { false }
    override var hasCommittedLoad: Bool { true }
    override var canGoBack: Bool { MainActor.assumeIsolated { !navigator.back.isEmpty } }
    override var canGoForward: Bool { MainActor.assumeIsolated { !navigator.forward.isEmpty } }
    override var isCreated: Bool { !closed }
    override var isClosed: Bool { closed }
    override var hasDevTools: Bool { false }

    override func loadURL(_ url: String) {
        if let address = BlasAddress(url) { MainActor.assumeIsolated { navigator.go(address) }; return }
        _ = delegate?.browser?(self, handsOffNavigationToURL: url, method: "GET")
    }
    override func reload() { MainActor.assumeIsolated { BlasService.shared.changed() } }
    override func reloadIgnoringCache() { reload() }
    override func stopLoading() {}
    override func goBack() { MainActor.assumeIsolated { navigator.goBack() } }
    override func goForward() { MainActor.assumeIsolated { navigator.goForward() } }
    override func zoomLevel() -> Double { 0 }
    override func setZoomLevel(_ level: Double) {}
    override func setFocused(_ focused: Bool) {
        MainActor.assumeIsolated {
            guard focused, let window = container.window, let view = container.subviews.first,
                  (window.firstResponder as? NSView)?.isDescendant(of: container) != true else { return }
            window.makeFirstResponder(view)
        }
    }
    override func probeBackgroundColor() {
        MainActor.assumeIsolated {
            let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            delegate?.browser(self, didReportThemeColor: dark ? "#1e1e1e" : "#ffffff")
        }
    }
    override func executeJavaScript(_ script: String) {}
    override func evaluate(inIsolatedWorld world: String, params: String, completion: @escaping (String?, String?) -> Void) {
        DispatchQueue.main.async { completion(nil, "a memory page has no document") }
    }
    override func sendDevToolsMethod(_ method: String, params: String, completion: @escaping (String?, String?) -> Void) {
        DispatchQueue.main.async { completion(nil, "\(method): a memory page has no document") }
    }
    override func sslStatus() -> CraSSLStatus? { nil }
    override func print() {}
    override func notifyMoveOrResizeStarted() {}

    override func close() {
        guard !closed else { return }
        closed = true
        MainActor.assumeIsolated {
            navigator.conversation.stop()
            for view in container.subviews { view.removeFromSuperview() }
        }
        DispatchQueue.main.async { [self] in delegate?.browserDidClose(self) }
    }

    /// Beside the Easels' hooks, whichever are set already.
    @MainActor static func register() {
        let (isNative, native) = (PageEngines.isNativePage, PageEngines.nativePage)
        PageEngines.isNativePage = { BlasAddress.matches($0) || isNative?($0) == true }
        PageEngines.nativePage = { frame, url, delegate, incognito, profilePath in
            BlasAddress.matches(url) ? BlasBrowser(frame: frame, url: url, delegate: delegate, incognito: incognito, profilePath: profilePath)
                : native?(frame, url, delegate, incognito, profilePath)
        }
    }
}
