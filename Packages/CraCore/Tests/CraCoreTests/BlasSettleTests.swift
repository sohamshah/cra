@testable import CraCore
import Testing

struct BlasSettleTests {
    @Test func startsAndLandsSoftlyAndNeverPasses() {
        var move = BlasSettle(pace: 14), seen = [0.0]
        move.go(to: 1)
        while !move.isAtRest { move.step(1 / 120); seen.append(move.value) }
        let steps = zip(seen, seen.dropFirst()).map { $1 - $0 }
        #expect(steps.allSatisfy { $0 >= 0 } && seen.last == 1)
        #expect(steps[0] < 0.001 && steps.last! < 0.002 && steps.max()! < 0.035)
        #expect(seen.count > 60 && seen.count < 132, "about a second at most: \(seen.count)")
    }

    @Test func theStepsMayBeOfAnyLength() {
        var small = BlasSettle(pace: 14), large = small
        small.go(to: 1); large.go(to: 1)
        for _ in 0..<30 { small.step(0.01) }
        large.step(0.3)
        #expect(abs(small.value - large.value) < 1e-9)
    }

    @Test func turnsBackWithoutAJolt() {
        var move = BlasSettle(pace: 14)
        move.go(to: 1)
        for _ in 0..<20 { move.step(1 / 120) }
        let before = move.value
        move.step(1 / 120)
        let speed = move.value - before, at = move.value
        move.go(to: 0)
        move.step(1 / 120)
        #expect(abs((move.value - at) - speed) < 0.01, "it goes on for a moment as it went")
        while !move.isAtRest { move.step(1 / 120); #expect(move.value >= 0 && move.value <= 1) }
        #expect(move.value == 0)
    }
}
