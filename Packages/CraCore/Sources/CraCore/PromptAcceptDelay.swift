import Foundation

/// When the granting button of a page's prompt takes a press. A page can get someone clicking and raise its prompt under
/// the pointer, so Allow ignores a press until the prompt has been up a moment. An ignored press starts the wait again:
/// someone clicking steadily never gets through, and a pause of the delay's length does.
///
/// Times are seconds on the clock mouse events carry (`systemUptime`): when the press was made, not when it is handled.
public struct PromptAcceptDelay: Equatable, Sendable {
    /// As Add Extension waits, for the same reason.
    public static let standard = ExtensionInstallDialogText.acceptDelay

    private let delay: TimeInterval
    /// Where the wait counts from; nil while the prompt isn't up, when nothing counts.
    private var heldFrom: TimeInterval?
    private var pressCounts = false

    public init(delay: TimeInterval = standard) {
        self.delay = delay
    }

    /// The prompt came up, or came back: the wait starts from here, and a press already begun is dropped.
    public mutating func shown(at time: TimeInterval) {
        heldFrom = time
        pressCounts = false
    }

    /// A press on the button began. Its start decides, however long it is held.
    @discardableResult
    public mutating func pressBegan(at time: TimeInterval) -> Bool {
        pressCounts = heldFrom.map { time - $0 >= delay } ?? false
        if !pressCounts, let from = heldFrom { heldFrom = max(from, time) }
        return pressCounts
    }

    /// The press ended: whether it answers the prompt.
    public mutating func pressEnded() -> Bool {
        defer { pressCounts = false }
        return pressCounts
    }
}
