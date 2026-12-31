import AppKit

/// The permission prompt's real buttons under real mouse events: Allow takes nothing in the prompt's first moment, Not Now
/// always answers. Each event carries the time it was made, so no check here waits.
@main
enum PermissionPromptClickTests {
    private static var checks = 0
    private static let actions = [DialogAction("Allow"), DialogAction("Not Now", role: .cancel)]
    private static let allow = NSApplication.ModalResponse.alertFirstButtonReturn
    private static let notNow = NSApplication.ModalResponse.alertSecondButtonReturn

    @MainActor
    static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        for form in ["popover", "card"] {
            checkClicks(form)
            checkAccessibility(form)
        }
        checkCardComesUpHeld()
        print("Permission prompt: \(checks) checks passed")
    }

    /// A prompt of either form in a window of its own, shown at 100 on the events' clock.
    @MainActor
    private final class Prompt {
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 300, height: 200),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        private(set) var answers: [Int] = []
        private var buttons: [String: NSView] = [:]
        private var shownAt: (TimeInterval) -> Void = { _ in }

        init(_ form: String, shownAt time: TimeInterval = 100) {
            window.isReleasedWhenClosed = false
            if form == "popover" {
                let view = PermissionPromptView(question: "Allow example.com to access your camera?", symbol: "camera.fill",
                                                actions: PermissionPromptClickTests.actions) { [weak self] in self?.answers.append($0) }
                add(view)
                for b in view.buttons { buttons[b.title] = b }
                shownAt = { view.shown(at: $0) }
            } else {
                let view = PermissionCardView(title: "example.com wants to use your camera",
                                              actions: PermissionPromptClickTests.actions) { [weak self] in self?.answers.append($0) }
                add(view)
                for b in view.buttons { buttons[b.title] = b }
                shownAt = { view.shown(at: $0) }
            }
            shownAt(time)
        }

        private func add(_ view: NSView) {
            view.setFrameSize(view.fittingSize)
            window.contentView!.addSubview(view)
            view.layoutSubtreeIfNeeded()
        }

        func showAgain(at time: TimeInterval) { shownAt(time) }
        func button(_ title: String) -> NSView { buttons[title]! }
        func click(_ title: String, down: TimeInterval, up: TimeInterval? = nil) {
            PermissionPromptClickTests.click(button(title), down: down, up: up)
        }
    }

    @MainActor
    private static func checkClicks(_ form: String) {
        var p = Prompt(form)
        p.click("Allow", down: 100.1)
        expect(p.answers.isEmpty, "\(form): a click on Allow as the prompt appears must not grant")
        p.click("Allow", down: 100.3, up: 101)
        expect(p.answers.isEmpty, "\(form): a press begun too early must not grant when it ends later")
        p.click("Allow", down: 100.6)
        expect(p.answers.isEmpty, "\(form): steady clicking must not get through once the first delay is over")
        p.click("Allow", down: 101.2)
        expect(p.answers == [0], "\(form): a click on Allow after the delay grants, once")

        p = Prompt(form)
        p.click("Not Now", down: 100)
        expect(p.answers == [1], "\(form): Not Now answers at once")

        p = Prompt(form)
        p.click("Allow", down: 101, up: nil)
        p.showAgain(at: 200)
        p.click("Allow", down: 200.1)
        expect(p.answers == [0], "\(form): a prompt shown again waits again")

        expect(p.button("Allow").acceptsFirstMouse(for: nil), "\(form): the first click after the delay still counts in a window behind")
    }

    @MainActor
    private static func checkAccessibility(_ form: String) {
        let now = ProcessInfo.processInfo.systemUptime
        let fresh = Prompt(form, shownAt: now + 60)
        expect(!fresh.button("Allow").accessibilityPerformPress() && fresh.answers.isEmpty,
               "\(form): an accessibility press on Allow as the prompt appears must not grant")
        expect(fresh.button("Not Now").accessibilityPerformPress() && fresh.answers == [1], "\(form): an accessibility press on Not Now answers at once")
        let settled = Prompt(form, shownAt: now - 60)
        expect(settled.button("Allow").accessibilityPerformPress() && settled.answers == [0], "\(form): an accessibility press on Allow after the delay grants")
    }

    /// `PermissionPopover` starts the delay as it puts a prompt up, for each request anew.
    @MainActor
    private static func checkCardComesUpHeld() {
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        for request in ["first", "second"] {
            var answer: NSApplication.ModalResponse?
            let popover = PermissionPopover(title: request, actions: actions)
            let before = ProcessInfo.processInfo.systemUptime
            popover.present(relativeTo: window.contentView!.bounds, of: window.contentView!) { answer = $0 }
            let up = ProcessInfo.processInfo.systemUptime
            let button = popover.card!.buttons.first { $0.title == "Allow" }!
            popover.card!.layoutSubtreeIfNeeded()
            click(button, down: before + 0.4)
            expect(answer == nil && popover.isUp, "the \(request) request's card must not be granted by a click as it appears")
            click(button, down: up + 1)
            expect(answer == allow && !popover.isUp, "the \(request) request's card is granted by a click after the delay")
        }
        var answer: NSApplication.ModalResponse?
        let popover = PermissionPopover(title: "third", actions: actions)
        popover.present(relativeTo: window.contentView!.bounds, of: window.contentView!) { answer = $0 }
        popover.card!.layoutSubtreeIfNeeded()
        click(popover.card!.buttons.first { $0.title == "Not Now" }!, down: 0)
        expect(answer == notNow, "a card is dismissed at once")
        window.close()
    }

    /// A press and its release in the middle of `button`, made at those times (the release right after without one).
    @MainActor
    private static func click(_ button: NSView, down: TimeInterval, up: TimeInterval? = nil) {
        let middle = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        for (type, time) in [(NSEvent.EventType.leftMouseDown, down), (.leftMouseUp, up ?? down + 0.05)] {
            let event = NSEvent.mouseEvent(with: type, location: middle, modifierFlags: [], timestamp: time,
                                           windowNumber: button.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
            if type == .leftMouseDown { button.mouseDown(with: event) } else { button.mouseUp(with: event) }
        }
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard condition() else { fatalError(message) }
        checks += 1
    }
}

enum CraLog {
    static func note(_ line: String) {}
}

enum TestGesture {
    static func click(at point: NSPoint, in window: NSWindow, time: TimeInterval? = nil) {}
}
