import CoreGraphics

/// The measures of Memex's tab and panel. They are this fork's own, not Arc's, so nothing here is measured from it; what
/// Arc's vocabulary has a role for is read from `Design`.
public enum MemexLook {
    public enum Size {
        public static let title: CGFloat = 22
        public static let field: CGFloat = 17
        public static let lead: CGFloat = Design.TypeSize.rowTitle
        public static let body: CGFloat = Design.TypeSize.body
        public static let note: CGFloat = Design.TypeSize.tooltip
        public static let caption: CGFloat = Design.TypeSize.caption
        public static let badge: CGFloat = Design.TypeSize.badge
        public static let sendGlyph: CGFloat = 20
    }
    public enum Radius {
        public static let field: CGFloat = Design.Radius.tile
        public static let block: CGFloat = Design.Radius.popover
        public static let row: CGFloat = Design.Radius.menuRow
        public static let icon: CGFloat = 3
        public static let bar: CGFloat = 1.5
    }
    /// Shares of the text's own colour, so they hold on a light and a dark ground.
    public enum Ink {
        public static let faint = 0.035
        public static let fill = 0.05
        public static let selected = 0.08
        public static let pressed = 0.1
        public static let border = 0.1
        public static let focusedBorder = 0.2
        public static let emptyBar = 0.07
        public static let bar = 0.24
        /// Of the accent colour, behind a chip that is on.
        public static let chosen = 0.16
        /// An edge or a point the pointer isn't near.
        public static let edge = 0.06
        public static let edgeWeight = 0.14
        public static let edgeNear = 0.4
        public static let edgeFaded = 0.04
        public static let pageRing = 0.5
        public static let pageRingFaded = 0.15
    }
}
