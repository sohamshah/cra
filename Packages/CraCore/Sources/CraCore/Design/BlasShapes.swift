import CoreGraphics

/// What kinds of thing there are in the graph, by shape: told apart without colour, at any size. On a square of 24, y down;
/// the first path is the outline, which a picked one fills, and the rest are its details.
public enum BlasShape: String, CaseIterable, Sendable {
    case page, topic, person, project, paper, organization, place, product

    public var paths: [String] {
        switch self {
        case .page: ["M6 5.25H18Q18.75 5.25 18.75 6V18Q18.75 18.75 18 18.75H6Q5.25 18.75 5.25 18V6Q5.25 5.25 6 5.25Z", "M8.7 10H15.3M8.7 13.8H14"]
        case .topic: ["M12 3L21 12L12 21L3 12Z", "M12 9.4V14.6M9.4 12H14.6"]
        case .person: [circle(12, 12, 7.5), circle(12, 12, 1.8)]
        case .project: ["M8 4.6H16L20 12L16 19.4H8L4 12Z", "M9.4 12H14.6"]
        case .paper: ["M6 4.5H14L18 8.5V19.5H6Z", "M13.5 4.5V9.2H18M9 13.2H15.1M9 16H13.8"]
        // Three the kit has no drawing for, in its line: a house front, a stake in the ground, a box with a lid.
        case .organization: ["M4.6 19.4V9.6L12 4.4L19.4 9.6V19.4Z", "M9.4 19.4V13.4H14.6V19.4"]
        case .place: ["M12 20.6L5.2 9.6Q4.6 4.2 12 4.2Q19.4 4.2 18.8 9.6Z", "M9.6 9.4H14.4"]
        case .product: ["M4.8 7.2H19.2V18.8H4.8Z", "M4.8 11H19.2M10.4 11V13.6H13.6V11"]
        }
    }

    public var outline: CGPath { BlasPath.path(paths[0]) }
    public var detail: CGPath { BlasPath.path(paths.dropFirst().joined(separator: " ")) }

    private func circle(_ x: Double, _ y: Double, _ r: Double) -> String {
        let k = r * 0.5523
        return "M\(x + r) \(y)C\(x + r) \(y + k) \(x + k) \(y + r) \(x) \(y + r)C\(x - k) \(y + r) \(x - r) \(y + k) \(x - r) \(y)"
            + "C\(x - r) \(y - k) \(x - k) \(y - r) \(x) \(y - r)C\(x + k) \(y - r) \(x + r) \(y - k) \(x + r) \(y)Z"
    }
}

/// The mark, a fossil pressed into a slip. The full drawing is for more than 24 points; the other is cut for 16 to 24.
public enum BlasFossil {
    /// On a square of 800 from (110, 102), y down.
    public static let box = CGRect(x: 110, y: 102, width: 800, height: 800)
    public static let full = BlasPath.path("""
    M343 279C341 233 380 209 463 192C499 184 524 203 533 231C549 282 583 269 615 266C642 263 660 277 671 303Q683 322 665 328L557 368\
    C526 380 511 394 515 417Q519 451 545 444L646 417Q666 411 672 429L680 453Q684 466 668 471L557 507C527 518 517 533 519 553\
    Q521 583 548 572L648 538Q667 532 674 550L681 574Q684 582 672 586L589 627C561 642 550 655 558 683C566 715 600 725 628 743\
    Q651 757 652 783Q660 808 630 803C562 801 523 785 373 793Q341 799 343 775C345 744 368 722 378 680C398 595 421 501 417 421\
    C414 378 400 356 381 343C355 326 344 303 343 279Z
    """)
    /// On a square of 16, y down.
    public static let smallBox = CGRect(x: 0, y: 0, width: 16, height: 16)
    public static let small = BlasPath.path("""
    M3.1 3.1C3.1 1.58 4.61 .78 6.4 .8C7.39 .82 7.83 1.6 8 2.18C8.57 3.42 9.63 2.94 10.76 2.86Q11.97 2.76 12.5 4.15L9 5.48\
    Q7.87 5.96 8.28 6.81Q8.42 7.21 9.07 7L12.05 6.13Q12.57 6.01 12.87 7.34L9.05 8.73Q8 9.14 8.35 10.09Q8.52 10.52 9.14 10.26\
    L12.05 9.37Q12.67 9.18 13 10.5L10.01 11.96Q8.98 12.5 9.51 13.16C9.97 13.74 11.76 13.9 12.01 14.76Q12.16 15.15 11.3 15.14\
    L3.7 15.03Q2.93 15.02 3.23 14.22C4.3 12.26 5.24 8.14 5.19 5.65C5.17 4.47 3.1 4.53 3.1 3.1Z
    """)

    /// The drawing for a square of this side.
    public static func drawing(side: CGFloat) -> (path: CGPath, box: CGRect) { side > 24 ? (full, box) : (small, smallBox) }

    /// It in the middle of a rectangle, as large as fits; `up` where y counts up.
    public static func path(in rect: CGRect, up: Bool = false) -> CGPath {
        let side = min(rect.width, rect.height), (path, box) = drawing(side: side), scale = side / box.width
        var place = CGAffineTransform(translationX: rect.midX, y: rect.midY).scaledBy(x: scale, y: up ? -scale : scale).translatedBy(x: -box.midX, y: -box.midY)
        return path.copy(using: &place) ?? path
    }
}
