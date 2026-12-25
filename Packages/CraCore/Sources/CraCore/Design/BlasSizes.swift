import CoreGraphics

extension BlasLook {
    public enum Size {
        /// Blas Slip: a view's name, smaller where the view is narrow.
        public static func title(width: CGFloat) -> CGFloat { min(52, max(34, (width * 0.05).rounded())) }
        /// Blas Slip: a page's or a person's own name, which may be long.
        public static func name(_ text: String) -> CGFloat { text.count > 80 ? 24 : text.count > 40 ? 28 : 38 }
        public static let day: CGFloat = 30
        public static let entry: CGFloat = 25
        public static let numeral: CGFloat = 24
        public static let empty: CGFloat = 28
        public static let panelTitle: CGFloat = 20
        /// On the picture of all the layers, which is a sheet of 1200 by 1800.
        public static let poster: CGFloat = 112
        public static let posterText: CGFloat = 21
        /// Blas Slip: what is pressed, and what names a part of a view.
        public static let place: CGFloat = 14
        public static let button: CGFloat = 13
        public static let chip: CGFloat = 12.5
        public static let label: CGFloat = 12
        /// The word in the member card's stamp.
        public static let stamp: CGFloat = 9
        /// The Mac's font: what is read.
        public static let field: CGFloat = 16
        public static let intro: CGFloat = 15
        public static let lead: CGFloat = Design.TypeSize.rowTitle
        public static let body: CGFloat = Design.TypeSize.body
        public static let note: CGFloat = Design.TypeSize.tooltip
        public static let caption: CGFloat = Design.TypeSize.caption
        public static let facts: CGFloat = 11.5
        public static let code: CGFloat = 11.5
        public static let glyph: CGFloat = 18
        public static let smallGlyph: CGFloat = 15
        /// From this size the mark shows its clay; below it is flat.
        public static let clayFrom: CGFloat = 100
    }
}
