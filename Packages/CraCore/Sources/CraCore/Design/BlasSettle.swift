import Foundation

/// A number on its way to another, as something heavy moves on wet clay: it starts softly, lands softly and never passes
/// where it is going. It can be sent back at any moment, and it turns without a jolt.
///
/// Three lags in a row, each following the one before it, solved exactly, so the steps may be of any length.
public struct BlasSettle: Equatable, Sendable {
    public private(set) var target: Double
    private var lags: (Double, Double, Double)
    /// How fast each lag closes up, a second. It has gone nine tenths of the way after 5.3 of these, all of it after about 9.
    public let pace: Double

    public init(_ value: Double = 0, pace: Double) { (target, lags, self.pace) = (value, (value, value, value), pace) }

    public var value: Double { lags.2 }
    public var isAtRest: Bool { value == target }

    public mutating func go(to target: Double) { self.target = target }
    public mutating func jump(to value: Double) { (target, lags) = (value, (value, value, value)) }

    /// On by `seconds`. The last thousandth is taken at once, or it would never arrive.
    public mutating func step(_ seconds: Double) {
        guard !isAtRest else { return }
        let turn = pace * max(0, seconds), left = exp(-turn)
        let (a, b, c) = (lags.0 - target, lags.1 - target, lags.2 - target)
        lags = (target + a * left, target + (b + turn * a) * left, target + (c + turn * b + turn * turn / 2 * a) * left)
        if max(abs(lags.0 - target), abs(lags.1 - target), abs(lags.2 - target)) < 0.001 { jump(to: target) }
    }

    public static func == (a: BlasSettle, b: BlasSettle) -> Bool { a.target == b.target && a.lags == b.lags && a.pace == b.pace }
}
