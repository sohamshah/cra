import AppKit
import CoreText
import CraCore
import SwiftUI

/// Blas Slip, the lettering of the name as a typeface (brand/blas/type). What names a part of the app, or is pressed, is set
/// in it. What is read is in the Mac's own font, and there is no third one.
enum BlasType {
    static func slip(_ size: CGFloat) -> Font { Font(nsSlip(size) as CTFont) }
    /// What a program reads: an address in a command, a list of rules.
    static func code(_ size: CGFloat) -> Font { .system(size: size, design: .monospaced) }

    static func nsSlip(_ size: CGFloat) -> NSFont {
        if let made = made.object(forKey: size as NSNumber) { return made }
        let font = make(size)
        made.setObject(font, forKey: size as NSNumber)
        return font
    }
    /// The graph asks for its labels' font on every frame.
    private static let made = NSCache<NSNumber, NSFont>()

    private static func make(_ size: CGFloat) -> NSFont {
        let cut = BlasLook.Cut(size: size), fallback = NSFont.systemFont(ofSize: size, weight: cut == .display ? .bold : .semibold)
        guard let face = faces[cut] else { return fallback }
        // A script it has no letters for is set in the Mac's font, as heavy.
        let descriptor = CTFontDescriptorCreateCopyWithAttributes(face, [kCTFontCascadeListAttribute: [fallback.fontDescriptor]] as CFDictionary)
        return CTFontCreateWithFontDescriptor(descriptor, size, nil) as NSFont
    }

    /// Read from the app's own files and never registered, so a copy the Mac has under the same name changes nothing.
    private static let faces: [BlasLook.Cut: CTFontDescriptor] = Dictionary(uniqueKeysWithValues: BlasLook.Cut.allCases.compactMap { cut in
        Bundle.main.url(forResource: cut.file, withExtension: "ttf", subdirectory: "fonts")
            .flatMap { (CTFontManagerCreateFontDescriptorsFromURL($0 as CFURL) as? [CTFontDescriptor])?.first }.map { (cut, $0) }
    })

    /// `cra://debug?blas=look`: whether both cuts came from the app's files.
    static var readout: String { "title=\(nsSlip(40).fontName) label=\(nsSlip(12).fontName)" }
}

/// Headings and buttons in Cra's own windows: the Mac's font, or this fork's lettering where it wears its look.
extension Font {
    static func heading(_ size: CGFloat, _ weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        ForkIdentity.wearsItsLook ? BlasType.slip(size) : .system(size: size, weight: weight, design: design)
    }
}
extension NSFont {
    static func heading(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont { ForkIdentity.wearsItsLook ? BlasType.nsSlip(size) : .systemFont(ofSize: size, weight: weight) }
}

extension View {
    /// The Mac's own buttons in here, with this fork's lettering on them where it wears its look. One with a style of its own keeps it.
    @ViewBuilder func headingButtons() -> some View { if ForkIdentity.wearsItsLook { buttonStyle(LetteredButton()) } else { self } }
}
private struct LetteredButton: PrimitiveButtonStyle {
    @Environment(\.controlSize) private var size
    func makeBody(configuration: Configuration) -> some View {
        // On the label itself: the Mac's style sets its own font on what is inside it.
        Button(role: configuration.role, action: configuration.trigger) {
            configuration.label.font(BlasType.slip(size == .mini || size == .small ? BlasLook.Size.label : BlasLook.Size.button))
        }.buttonStyle(.automatic)
    }
}
