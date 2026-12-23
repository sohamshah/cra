import CraCore
import MemexKit
import SwiftUI

/// An answer's Markdown, block by block. Nothing in it is fetched: an image a page talked the model into writing would
/// tell its server what was asked.
struct MemexMarkdown: View {
    let text: String
    /// Each cited page's number, by its id.
    var numbers: [Int64: Int] = [:]
    /// Too narrow for a table's columns: each row is a paragraph of its own.
    var narrow = false

    enum Block: Equatable {
        case heading(Int, String), paragraph(String), item(String, marker: String, level: Int), quote(String), code(String), rule
        case table([[String]])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(Self.blocks(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .heading(let level, let line): Text(inline(line)).font(.system(size: level == 1 ? MemexLook.Size.field : MemexLook.Size.lead, weight: .semibold)).padding(.top, 4)
                case .paragraph(let line): Text(inline(line))
                case .item(let line, let marker, let level):
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(marker).foregroundStyle(.secondary).monospacedDigit()
                        Text(inline(line))
                    }.padding(.leading, CGFloat(level) * 16 + 2)
                case .quote(let line):
                    Text(inline(line)).foregroundStyle(.secondary).padding(.leading, 11)
                        .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: MemexLook.Radius.bar).fill(.tertiary).frame(width: 3) }
                case .code(let source):
                    ScrollView(.horizontal, showsIndicators: false) { Text(source).font(.system(size: MemexLook.Size.note, design: .monospaced)).padding(10) }
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: MemexLook.Radius.row))
                case .table(let rows) where narrow && (rows.first?.count ?? 0) > 1:
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(rows.dropFirst().enumerated()), id: \.offset) { _, row in
                            VStack(alignment: .leading, spacing: 3) {
                                ForEach(Array(row.enumerated()), id: \.offset) { column, cell in
                                    if column == 0 { Text(inline(cell)).fontWeight(.medium) }
                                    else if !cell.isEmpty { Text(inline((row.count > 2 ? "\(rows[0].indices.contains(column) ? rows[0][column] : ""): " : "") + cell)).foregroundStyle(.secondary) }
                                }
                            }
                        }
                    }
                case .table(let rows):
                    ScrollView(.horizontal, showsIndicators: false) {
                        Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 6) {
                            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                                GridRow { ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                    Text(inline(cell)).fontWeight(index == 0 ? .semibold : .regular).fixedSize(horizontal: false, vertical: true).frame(minWidth: 60, maxWidth: 280, alignment: .leading)
                                } }
                                if index == 0 { Divider() }
                            }
                        }
                    }
                case .rule: Divider()
                }
            }
        }
        .font(.system(size: MemexLook.Size.body))
        .lineSpacing(3)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func inline(_ line: String) -> AttributedString {
        let linked = Self.citing(line, numbers: numbers)
        return (try? AttributedString(markdown: linked, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(line)
    }

    /// `[p12, p7]` as links with the pages' numbers.
    static func citing(_ line: String, numbers: [Int64: Int]) -> String {
        var out = "", rest = Substring(line)
        while let open = rest.firstIndex(of: "["), let close = rest[open...].firstIndex(of: "]") {
            let inside = rest[rest.index(after: open)..<close]
            let parts = inside.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            let ids = parts.compactMap { $0.hasPrefix("p") ? Int64($0.dropFirst()) : nil }
            out += rest[..<open]
            if !parts.isEmpty, ids.count == parts.count {
                out += ids.map { "[\u{2009}\(numbers[$0].map(String.init) ?? "·")\u{2009}](memex://page?id=\($0))" }.joined()
            } else { out += rest[open...close] }
            rest = rest[rest.index(after: close)...]
        }
        return out + rest
    }

    static func blocks(_ text: String) -> [Block] {
        var found: [Block] = [], paragraph: [String] = [], code: [String]?, table: [[String]] = []
        func end() {
            if !paragraph.isEmpty { found.append(.paragraph(paragraph.joined(separator: " "))); paragraph = [] }
            if !table.isEmpty { found.append(.table(table)); table = [] }
        }
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                if let lines = code { found.append(.code(lines.joined(separator: "\n"))); code = nil } else { end(); code = [] }
                continue
            }
            if code != nil { code?.append(raw); continue }
            if line.isEmpty { end(); continue }
            if line.hasPrefix("|"), line.hasSuffix("|"), line.count > 2 {
                if !paragraph.isEmpty { end() }
                let cells = line.dropFirst().dropLast().components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                if !cells.allSatisfy({ !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } }) { table.append(cells) }
                continue
            }
            if !table.isEmpty { end() }
            let level = raw.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) } / 2
            let hashes = line.prefix { $0 == "#" }.count
            if (1...6).contains(hashes), line.dropFirst(hashes).hasPrefix(" ") { end(); found.append(.heading(hashes, String(line.dropFirst(hashes + 1)))) }
            else if line == "---" || line == "***" { end(); found.append(.rule) }
            else if let mark = ["- ", "* ", "• "].first(where: line.hasPrefix) { end(); found.append(.item(String(line.dropFirst(mark.count)), marker: "•", level: min(level, 4))) }
            else if let number = line.range(of: #"^\d{1,3}[.)] "#, options: .regularExpression) {
                end(); found.append(.item(String(line[number.upperBound...]), marker: String(line[number]).trimmingCharacters(in: .whitespaces), level: min(level, 4)))
            } else if line.hasPrefix(">") { end(); found.append(.quote(line.dropFirst().trimmingCharacters(in: .whitespaces))) }
            else { paragraph.append(line) }
        }
        if let lines = code { found.append(.code(lines.joined(separator: "\n"))) }
        end()
        return found
    }
}
