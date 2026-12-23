import Foundation
import PDFKit

/// A page's words from its source, for one that no browser has open.
public enum PageText {
    static let longest = 400_000
    private static let raw: Set<String> = ["script", "style", "noscript", "template", "svg", "iframe", "textarea", "select", "button", "object", "math"]
    private static let furniture: Set<String> = ["nav", "footer", "aside", "form", "dialog"]
    private static let blocks: Set<String> = ["p", "div", "section", "article", "li", "ul", "ol", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "pre", "tr", "table", "dl", "dt", "dd",
                                              "figure", "figcaption", "main", "header", "br", "hr", "details", "summary"]

    /// nil for a page that asks for a password.
    public static func html(_ source: String) -> PageReading? {
        let bytes = Array(source.utf8)
        var reading = PageReading(), meta: [String: String] = [:], authors: [String] = []
        var whole: [UInt8] = [], main: [UInt8] = []
        var skipped: [String] = [], mainDepth = 0, title: [UInt8] = [], inTitle = false, at = 0
        func add(_ slice: ArraySlice<UInt8>) {
            if inTitle { title += slice; return }
            guard skipped.isEmpty, whole.count < longest else { return }
            whole += slice
            if mainDepth > 0 { main += slice }
        }
        while at < bytes.count {
            guard bytes[at] == UInt8(ascii: "<") else {
                let next = bytes[at...].firstIndex(of: UInt8(ascii: "<")) ?? bytes.count
                add(bytes[at..<next])
                at = next
                continue
            }
            if bytes[at...].starts(with: Array("<!--".utf8)) {
                at = find("-->", in: bytes, from: at + 4).map { $0 + 3 } ?? bytes.count
                continue
            }
            guard at + 1 < bytes.count, isNameStart(bytes[at + 1]) || bytes[at + 1] == UInt8(ascii: "/") || bytes[at + 1] == UInt8(ascii: "!") || bytes[at + 1] == UInt8(ascii: "?") else {
                add(bytes[at...at]); at += 1
                continue
            }
            let tag = Tag(bytes, at)
            at = tag.end
            let name = tag.name
            if tag.closes {
                if name == "title" { inTitle = false }
                if skipped.last == name { skipped.removeLast() }
                if name == "main" || name == "article" { mainDepth = max(0, mainDepth - 1) }
            } else if name == "title", title.isEmpty { inTitle = true }
            else if name == "html" { reading.language = tag.attributes()["lang"] ?? "" }
            else if name == "input", tag.attributes()["type"]?.lowercased() == "password" { return nil }
            else if name == "meta" {
                let attributes = tag.attributes()
                if let content = attributes["content"], !content.isEmpty, let key = (attributes["property"] ?? attributes["name"] ?? attributes["itemprop"])?.lowercased() {
                    if key == "citation_author" { authors.append(content.split(separator: ",").reversed().map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")) }
                    else if meta[key] == nil { meta[key] = content }
                }
            } else if raw.contains(name), !tag.isEmpty {
                // Its text is not markup: what looks like a tag in a script is a string.
                at = find("</" + name, in: bytes, from: at, ignoringCase: true) ?? bytes.count
            } else if furniture.contains(name), !tag.isEmpty { skipped.append(name) }
            else if name == "main" || name == "article" { mainDepth += 1 }
            if blocks.contains(name) { add([UInt8(ascii: "\n")][...]) }
        }
        let body = clean(main), all = body.count >= 400 ? body : clean(whole)
        reading.text = all
        reading.title = clean(title).replacingOccurrences(of: "\n", with: " ")
        if reading.title.isEmpty { reading.title = meta["og:title"] ?? "" }
        reading.about = String((meta["citation_abstract"] ?? meta["description"] ?? meta["og:description"] ?? meta["twitter:description"] ?? "").prefix(3000))
        reading.author = authors.isEmpty ? (meta["author"] ?? "") : authors.prefix(8).joined(separator: ", ")
        reading.siteName = meta["og:site_name"] ?? ""
        reading.image = meta["og:image"] ?? ""
        reading.tags = (meta["keywords"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(12).map { $0 }
        return reading
    }

    public static func pdf(_ document: PDFDocument) -> PageReading? {
        guard !document.isLocked else { return nil }
        var reading = PageReading(), text = ""
        for index in 0..<min(document.pageCount, 120) where text.count < longest {
            autoreleasepool { text += (document.page(at: index)?.string ?? "") + "\n" }
        }
        // Lines broken to fit the paper are one paragraph.
        text = text.replacingOccurrences(of: #"-\n(?=[a-z])"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?<![.:!?])\n(?=[a-z(])"#, with: " ", options: .regularExpression)
        reading.text = clean(Array(text.utf8), entities: false)
        guard reading.text.count > 40 else { return nil }
        reading.title = (document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        reading.author = (document.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // "Microsoft Word - final2.docx" names a file, not what is in it.
        if reading.title.count < 8 || reading.title.range(of: #"\.(docx?|tex|dvi|indd|pdf|pptx?)$|^Microsoft Word|^untitled"#, options: [.regularExpression, .caseInsensitive]) != nil {
            let lines: [Substring] = reading.text.split(whereSeparator: \.isNewline)
            reading.title = lines.first { $0.count > 12 && $0.count < 180 }.map(String.init) ?? ""
        }
        return reading
    }

    // MARK: Markup

    private static func isNameStart(_ byte: UInt8) -> Bool { (65...90).contains(byte) || (97...122).contains(byte) }

    private static func find(_ text: String, in bytes: [UInt8], from start: Int, ignoringCase: Bool = false) -> Int? {
        let wanted = Array(text.utf8)
        guard bytes.count >= wanted.count, start <= bytes.count - wanted.count else { return nil }
        var at = start
        while at <= bytes.count - wanted.count {
            guard let first = bytes[at...].firstIndex(of: wanted[0]), first <= bytes.count - wanted.count else { return nil }
            if (0..<wanted.count).allSatisfy({ bytes[first + $0] == wanted[$0] || (ignoringCase && isNameStart(wanted[$0]) && bytes[first + $0] | 0x20 == wanted[$0] | 0x20) }) { return first }
            at = first + 1
        }
        return nil
    }

    private struct Tag {
        var name = "", closes = false, isEmpty = false, end: Int
        private let inside: ArraySlice<UInt8>

        init(_ bytes: [UInt8], _ start: Int) {
            var at = start + 1
            if bytes[at] == UInt8(ascii: "/") { closes = true; at += 1 }
            let named = at
            while at < bytes.count, PageText.isNameStart(bytes[at]) || (48...57).contains(bytes[at]) || bytes[at] == UInt8(ascii: "-") { at += 1 }
            name = String(decoding: bytes[named..<at], as: UTF8.self).lowercased()
            let attributes = at
            var quote: UInt8?
            while at < bytes.count {
                let byte = bytes[at]
                if let open = quote { if byte == open { quote = nil } }
                else if byte == UInt8(ascii: "\"") || byte == UInt8(ascii: "'") { quote = byte }
                else if byte == UInt8(ascii: ">") { break }
                at += 1
            }
            inside = bytes[min(attributes, at)..<at]
            isEmpty = inside.last == UInt8(ascii: "/")
            end = min(at + 1, bytes.count)
        }

        func attributes() -> [String: String] {
            var found: [String: String] = [:]
            let text = String(decoding: inside, as: UTF8.self)
            for match in text.matches(of: #/([a-zA-Z:_-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))/#) {
                found[match.1.lowercased()] = PageText.decoded(String(match.2 ?? match.3 ?? match.4 ?? "")).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return found
        }
    }

    static func clean(_ bytes: [UInt8], entities: Bool = true) -> String {
        let text = String(decoding: bytes, as: UTF8.self)
        let plain = entities ? decoded(text) : text
        return plain.split(whereSeparator: \.isNewline).lazy
            .map { $0.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\u{a0}" || $0 == "\u{200b}" }).joined(separator: " ") }
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "mdash": "—", "ndash": "–", "hellip": "…", "rsquo": "’", "lsquo": "‘", "rdquo": "”", "ldquo": "“",
        "copy": "©", "reg": "®", "trade": "™", "middot": "·", "bull": "•", "times": "×", "deg": "°", "euro": "€", "pound": "£", "eacute": "é", "egrave": "è", "aacute": "á", "agrave": "à",
        "ouml": "ö", "uuml": "ü", "auml": "ä", "ccedil": "ç", "ntilde": "ñ", "oacute": "ó", "iacute": "í", "szlig": "ß", "rarr": "→", "larr": "←", "laquo": "«", "raquo": "»", "zwnj": "", "shy": "",
    ]

    static func decoded(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = "", rest = Substring(text)
        while let start = rest.firstIndex(of: "&") {
            out += rest[..<start]
            let tail = rest[rest.index(after: start)...]
            guard let end = tail.prefix(12).firstIndex(of: ";") else { out += "&"; rest = tail; continue }
            let name = tail[..<end]
            let code = name.hasPrefix("#x") || name.hasPrefix("#X") ? UInt32(name.dropFirst(2), radix: 16) : name.hasPrefix("#") ? UInt32(name.dropFirst()) : nil
            if let code, let scalar = Unicode.Scalar(code) { out.unicodeScalars.append(scalar) }
            else if let known = named[String(name)] { out += known }
            else { out += "&"; rest = tail; continue }
            rest = tail[tail.index(after: end)...]
        }
        return out + rest
    }
}
