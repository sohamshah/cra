import Foundation

/// A page's kept text as something to read again. Only its words are kept, a line for each block, so what was a heading is
/// told by its shape: short, without a full stop, and over something longer.
public enum KeptText {
    public struct Block: Identifiable, Sendable, Equatable {
        public enum Kind: Sendable { case heading, text }
        public let id: Int
        public let kind: Kind
        public let text: String
        /// The highlighted parts of `text`.
        public let marks: [Range<String.Index>]
    }

    /// `title`: said over it already, so not again at its head. `highlights`: the texts saved from the page.
    public static func blocks(_ body: String, title: String = "", highlights: [String] = []) -> [Block] {
        var lines = body.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if let first = lines.first, first.count > 3, title.localizedCaseInsensitiveContains(first) { lines.removeFirst() }
        let saved = highlights.flatMap { $0.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) } }.filter { $0.count > 2 }
        return lines.enumerated().map { i, line in
            let next = i + 1 < lines.count ? lines[i + 1] : ""
            let isHeading = line.count <= 90 && line.contains(where: \.isLetter) && !(line.last.map { ".,;:!)”\"…".contains($0) } ?? true) && next.count > max(110, line.count * 2)
            return Block(id: i, kind: isHeading ? .heading : .text, text: line, marks: saved.compactMap { line.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) })
        }
    }

    /// Where the Web Archive has the page as it was about then: it goes to the copy nearest to the date.
    public static func archive(of address: String, on date: Date) -> String? {
        guard let host = URL(string: address)?.host(), host.contains("."), address.hasPrefix("http") else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "https://web.archive.org/web/%04d%02d%02d/", day.year ?? 0, day.month ?? 0, day.day ?? 0) + address
    }
}
