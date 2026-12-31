import CraCore
import Testing

/// When a permission prompt's Allow takes a press: a page can get someone clicking and raise the prompt under the pointer.
/// Times are seconds on the clock mouse events carry.
struct PromptAcceptDelayTests {
    /// A prompt's Allow, shown at 100 unless told otherwise.
    private final class Allow {
        private var delay = PromptAcceptDelay()
        init(shownAt time: Double? = 100) { if let time { show(at: time) } }
        func show(at time: Double) { delay.shown(at: time) }
        func press(at time: Double) { delay.pressBegan(at: time) }
        func release() -> Bool { delay.pressEnded() }
        func click(at time: Double) -> Bool { press(at: time); return release() }
    }

    @Test func waitsAsLongAsAnExtensionInstall() {
        #expect(PromptAcceptDelay.standard == ExtensionInstallDialogText.acceptDelay)
    }

    @Test(arguments: [(100.0, false), (100.25, false), (100.49, false), (100.5, true), (103.0, true)])
    func aClickCountsOnceThePromptHasBeenUp(time: Double, counts: Bool) {
        let allow = Allow()
        #expect(allow.click(at: time) == counts)
    }

    /// A click made before the prompt came up and handled after it, as when the main thread was busy.
    @Test func aClickFromBeforeThePromptIsIgnored() {
        let allow = Allow()
        #expect(!allow.click(at: 99))
        #expect(!allow.click(at: 100.49))
    }

    @Test func nothingCountsBeforeThePromptIsShown() {
        let allow = Allow(shownAt: nil)
        #expect(!allow.click(at: 100))
    }

    /// Only the press's start is timed: holding the button past the delay doesn't turn an early press into an answer.
    @Test func aPressBegunTooEarlyIsIgnoredHoweverLongItIsHeld() {
        let allow = Allow()
        allow.press(at: 100.1)
        #expect(!allow.release())
    }

    @Test func aReleaseWithoutAPressIsIgnored() {
        let allow = Allow()
        #expect(!allow.release())
        #expect(allow.click(at: 101))
        #expect(!allow.release())
    }

    /// Someone clicking steadily, as a game asks for, never gets through; a pause of the delay's length does.
    @Test func eachIgnoredClickStartsTheWaitAgain() {
        let allow = Allow()
        for i in 1...10 { #expect(!allow.click(at: 100 + Double(i) * 0.25)) }
        #expect(allow.click(at: 103))
    }

    @Test func shownAgainItWaitsAgain() {
        let allow = Allow()
        allow.press(at: 101)
        allow.show(at: 102)
        #expect(!allow.release())
        #expect(!allow.click(at: 102.25))
        #expect(allow.click(at: 102.75))
    }
}
