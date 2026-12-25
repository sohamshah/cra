import AppKit
import CraCore
import SwiftUI

// BlasLook's tones as colours (CraCore). In a file of their own, for the tests that compile a few of the app's views.

extension NSColor {
    /// Light or dark by where it is drawn.
    static func blas(_ tone: BlasLook.Tone) -> NSColor { blasTones[tone]! }
    static func blas(_ tone: BlasLook.Tone, dark: Bool) -> NSColor { NSColor(Color(hex: tone.hex(dark: dark))) }
    /// Where Cra's own views have a colour: this fork's for the same purpose, or Cra's in a copy without the look.
    static func look(_ tone: BlasLook.Tone, _ cras: @autoclosure () -> NSColor) -> NSColor { ForkIdentity.wearsItsLook ? .blas(tone) : cras() }
    private static let blasTones: [BlasLook.Tone: NSColor] = Dictionary(uniqueKeysWithValues: BlasLook.Tone.allCases.map { tone in
        let (light, dark) = (blas(tone, dark: false), blas(tone, dark: true))
        return (tone, NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
    })
}

extension Color {
    static func blas(_ tone: BlasLook.Tone) -> Color { Color(nsColor: .blas(tone)) }
    /// As `NSColor.look`.
    static func look(_ tone: BlasLook.Tone, _ cras: @autoclosure () -> Color) -> Color { ForkIdentity.wearsItsLook ? .blas(tone) : cras() }
}
extension ShapeStyle where Self == Color {
    static func blas(_ tone: BlasLook.Tone) -> Color { Color.blas(tone) }
}
