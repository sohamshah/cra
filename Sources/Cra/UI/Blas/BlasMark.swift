import AppKit

/// Blas's mark, for a tab and a panel's head: a path that falls, meets a body and is bent round it. `brand/blas/mark-small.svg`,
/// drawn here so it is sharp at any size, in colours that read on a light and a dark sidebar.
enum BlasMark {
    static let icon = NSImage(size: NSSize(width: 32, height: 32), flipped: true) { box in
        draw(in: box, path: NSColor(srgbRed: 0.35, green: 0.53, blue: 0.76, alpha: 1), body: NSColor(srgbRed: 0.95, green: 0.42, blue: 0.11, alpha: 1))
        return true
    }

    /// In a square 100 wide, y down: the stem's top, the circles its two edges follow round, and the body in them.
    private static let top: CGFloat = 6.25
    private static let outer = (center: NSPoint(x: 50, y: 56.25), radius: CGFloat(37.5), tip: CGFloat(-70))
    private static let inner = (center: NSPoint(x: 51.59, y: 45.11), radius: CGFloat(26.59), tip: CGFloat(-65))
    private static let bodyRadius: CGFloat = 17.39

    static func draw(in box: NSRect, path ink: NSColor, body: NSColor) {
        let shape = NSBezierPath()
        shape.move(to: NSPoint(x: outer.center.x - outer.radius, y: top))
        shape.appendArc(withCenter: outer.center, radius: outer.radius, startAngle: 180, endAngle: outer.tip, clockwise: true)
        shape.appendArc(withCenter: inner.center, radius: inner.radius, startAngle: inner.tip, endAngle: 180, clockwise: false)
        shape.line(to: NSPoint(x: inner.center.x - inner.radius, y: top))
        shape.close()
        let dot = NSBezierPath(ovalIn: NSRect(x: inner.center.x - bodyRadius, y: inner.center.y - bodyRadius, width: bodyRadius * 2, height: bodyRadius * 2))
        var place = AffineTransform(translationByX: box.midX, byY: box.midY)
        place.scale(min(box.width, box.height) / 100)
        place.translate(x: -50, y: -50)
        for (part, color) in [(shape, ink), (dot, body)] {
            part.transform(using: place)
            color.set()
            part.fill()
        }
    }
}
