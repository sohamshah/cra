import AppKit

/// Memex's mark: joined points. Drawn, so it is sharp at any size, in a colour that reads on a light and a dark sidebar.
enum MemexMark {
    static let icon = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { box in
        draw(in: box, ink: NSColor(srgbRed: 0.47, green: 0.36, blue: 0.93, alpha: 1))
        return true
    }

    /// Where the points are and how large, in a unit square.
    static let points: [(x: CGFloat, y: CGFloat, radius: CGFloat)] = [(0.5, 0.52, 0.15), (0.2, 0.8, 0.095), (0.83, 0.74, 0.11), (0.24, 0.2, 0.11), (0.74, 0.2, 0.08)]

    static func draw(in box: NSRect, ink: NSColor) {
        ink.set()
        let side = min(box.width, box.height)
        func at(_ index: Int) -> NSPoint { NSPoint(x: box.midX + (points[index].x - 0.5) * side, y: box.midY + (points[index].y - 0.5) * side) }
        for index in points.indices.dropFirst() {
            let line = NSBezierPath()
            line.lineWidth = side * 0.055
            line.move(to: at(0))
            line.line(to: at(index))
            line.stroke()
        }
        for (index, point) in points.enumerated() {
            let radius = point.radius * side, center = at(index)
            NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)).fill()
        }
    }
}
