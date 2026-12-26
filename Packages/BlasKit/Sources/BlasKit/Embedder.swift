import Accelerate
import Foundation
import NaturalLanguage

/// Text as a direction in Apple's on-device word space: its words' vectors averaged, common words left out. On short
/// queries against page titles and passages this found the right page first twice as often as the system's sentence
/// models did, and a page takes under a millisecond. Words it doesn't know (names, jargon) are the keyword index's job.
public final class Embedder: @unchecked Sendable {
    /// Raise it when vectors made before no longer compare with new ones: pages are embedded again.
    public static let version = 2
    public static let dimension = 300

    static let keptWords = 4000

    private let model: NLEmbedding?
    private let lock = NSLock()
    private var kept: [String: [Float]?] = [:]

    public init() { model = NLEmbedding.wordEmbedding(for: .english) }

    public var isAvailable: Bool { model?.dimension == Self.dimension }

    static let common: Set<String> = Set("""
        a about above after again against all also am an and any are as at be because been before being below between both but by can cannot
        could did do does doing done down during each else etc ever few for from further get gets getting go goes going got had has have having
        he her here hers him his how i if in into is it its itself just let like ll made make makes many may me might more most much must my
        no nor not now of off on once one only or other our ours out over own per re same say says see seen she should so some such than that
        the their them then there these they this those through to too two under until up upon us use used using ve very via want was way we
        well were what when where which while who whom why will with within without would yes yet you your yours www http https com org net
        html htm page home site click new
        blog blogs doc docs documentation wiki wikipedia collection collections official website webpage index untitled login signin
        dashboard account overview welcome github huggingface youtube twitter reddit arxiv pdf post posts
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    static func words(_ text: String) -> [String] {
        text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init).filter { $0.count > 1 && !common.contains($0) }
    }

    /// The words that tell what a text is about, each once.
    static func telling(_ text: String) -> Set<String> { Set(words(text)) }

    private func vector(word: String) -> [Float]? {
        if let known = kept[word] { return known }
        let found = model?.vector(for: word).map { $0.map(Float.init) }
        // 1.2 KB each. Looking one up takes microseconds; only a long run over many pages gains from keeping them.
        if kept.count >= Self.keptWords { kept.removeAll(keepingCapacity: true) }
        kept[word] = .some(found)
        return found
    }

    func rest() {
        lock.lock()
        defer { lock.unlock() }
        kept = [:]
    }

    /// Unit length, or nil when it knows none of the words.
    public func vector(_ text: String) -> [Float]? {
        guard isAvailable else { return nil }
        lock.lock()
        defer { lock.unlock() }
        var sum = [Float](repeating: 0, count: Self.dimension)
        var counts: [String: Int] = [:]
        for word in Self.words(text) { counts[word, default: 0] += 1 }
        var known = false
        for (word, count) in counts {
            guard let v = vector(word: word), v.count == Self.dimension else { continue }
            known = true
            // A word said twenty times says little more than one said five.
            var weight = Float(1 + log(Double(count)))
            vDSP_vsma(v, 1, &weight, sum, 1, &sum, 1, vDSP_Length(Self.dimension))
        }
        return known ? Self.unit(sum) : nil
    }

    /// Several texts as one direction, each with the same say however long it is.
    public func vector(of texts: [String]) -> [Float]? {
        let known = texts.compactMap { vector($0) }
        guard var sum = known.first else { return nil }
        for v in known.dropFirst() { for i in sum.indices { sum[i] += v[i] } }
        return Self.unit(sum)
    }

    static func unit(_ v: [Float]) -> [Float]? {
        var norm: Float = 0
        vDSP_svesq(v, 1, &norm, vDSP_Length(v.count))
        norm = norm.squareRoot()
        guard norm > 1e-6 else { return nil }
        var scale = 1 / norm
        var out = [Float](repeating: 0, count: v.count)
        vDSP_vsmul(v, 1, &scale, &out, 1, vDSP_Length(v.count))
        return out
    }

    /// A byte a dimension. The largest component takes the whole range; length is made up for when read back.
    public static func packed(_ v: [Float]) -> Data {
        let peak = v.reduce(Float(0)) { max($0, abs($1)) }
        guard peak > 0 else { return Data(count: v.count) }
        return Data(v.map { UInt8(bitPattern: Int8(($0 / peak * 127).rounded())) })
    }

    public static func unpacked(_ data: Data) -> [Float]? {
        guard data.count == dimension else { return nil }
        return unit(data.map { Float(Int8(bitPattern: $0)) })
    }
}

/// Every passage's vector in memory, searched whole: 100,000 of them take 30 MB and a few milliseconds.
public struct VectorIndex: Sendable {
    public struct Hit: Sendable, Equatable {
        public let page: Int64
        public let passage: Int64
        public let score: Float
    }

    private var bytes: [Int8] = []
    /// `gone` where the passage was replaced or has no vector.
    private var pages: [Int64] = []
    private var passages: [Int64] = []
    private var lengths: [Float] = []
    /// The mean direction: every text shares some of it, and what is left after taking it away tells texts apart.
    private var mean = [Float](repeating: 0, count: Embedder.dimension)
    /// 1 / length of each vector once centred, in the stored bytes' scale.
    private var scale: [Float] = []
    private var live = 0
    /// What there was when the mean was taken.
    private var centredAt = 0

    private static let gone: Int64 = .min

    public init() {}
    public init(_ entries: [(page: Int64, passage: Int64, vector: Data)]) {
        reserve(entries.count)
        for entry in entries { append(page: entry.page, passage: entry.passage, vector: entry.vector) }
        centre()
    }

    public var count: Int { live }
    /// Much was replaced or added since it was made: the rows are to be read anew.
    public var isStale: Bool { pages.count > live + live / 4 + 200 || live > centredAt + centredAt / 4 + 200 }

    mutating func reserve(_ count: Int) {
        bytes.reserveCapacity(count * Embedder.dimension)
        pages.reserveCapacity(count); passages.reserveCapacity(count); lengths.reserveCapacity(count); scale.reserveCapacity(count)
    }

    /// Adds a passage. Until `centre`, or in an index already centred, it is found at once.
    mutating func append(page: Int64, passage: Int64, vector: Data) {
        guard vector.count == Embedder.dimension else { return }
        vector.withUnsafeBytes { bytes.append(contentsOf: $0.bindMemory(to: Int8.self)) }
        pages.append(page)
        passages.append(passage)
        var row = [Float](repeating: 0, count: Embedder.dimension), squares: Float = 0
        read(pages.count - 1, into: &row)
        vDSP_svesq(row, 1, &squares, vDSP_Length(row.count))
        lengths.append(max(squares.squareRoot(), 1e-6))
        scale.append(centredScale(pages.count - 1, &row))
        live += 1
    }

    /// Takes the pages' passages out.
    mutating func remove(pages removed: Set<Int64>) {
        guard !removed.isEmpty else { return }
        for i in pages.indices where removed.contains(pages[i]) { pages[i] = Self.gone; live -= 1 }
    }

    /// Takes the mean of what is here now.
    mutating func centre() {
        let d = Embedder.dimension
        var row = [Float](repeating: 0, count: d), total = row
        centredAt = live
        // Centring a handful of texts would subtract what they are about.
        if live >= 20 {
            for i in pages.indices where pages[i] != Self.gone {
                read(i, into: &row)
                var weight = 1 / lengths[i]
                vDSP_vsma(row, 1, &weight, total, 1, &total, 1, vDSP_Length(d))
            }
            var by = 1 / Float(live)
            vDSP_vsmul(total, 1, &by, &mean, 1, vDSP_Length(d))
        }
        for i in pages.indices { read(i, into: &row); scale[i] = centredScale(i, &row) }
    }

    /// `row` holds the passage's bytes, and is used up.
    private func centredScale(_ index: Int, _ row: inout [Float]) -> Float {
        let d = vDSP_Length(row.count)
        var weight = 1 / lengths[index], squares: Float = 0
        vDSP_vsmul(row, 1, &weight, &row, 1, d)
        vDSP_vsub(mean, 1, row, 1, &row, 1, d)
        vDSP_svesq(row, 1, &squares, d)
        return 1 / max(squares.squareRoot(), 1e-3)
    }

    private func read(_ index: Int, into row: inout [Float]) {
        let d = Embedder.dimension
        bytes.withUnsafeBufferPointer { vDSP_vflt8($0.baseAddress! + index * d, 1, &row, 1, vDSP_Length(d)) }
    }

    /// The passages nearest `query` (unit length), best first, at most `limit`; `perPage` of one page.
    public func nearest(_ query: [Float], limit: Int, perPage: Int = 1, excluding: Set<Int64> = [], atLeast floor: Float = 0.2) -> [Hit] {
        let d = Embedder.dimension, n = pages.count
        guard n > 0, query.count == d, limit > 0 else { return [] }
        var centred = [Float](repeating: 0, count: d)
        vDSP_vsub(mean, 1, query, 1, &centred, 1, vDSP_Length(d))
        guard let q = Embedder.unit(centred) else { return [] }
        var shift: Float = 0
        vDSP_dotpr(mean, 1, q, 1, &shift, vDSP_Length(d))
        var scores = [Float](repeating: 0, count: n)
        let block = 1024
        var floats = [Float](repeating: 0, count: block * d)
        bytes.withUnsafeBufferPointer { source in
            scores.withUnsafeMutableBufferPointer { out in
                var start = 0
                while start < n {
                    let rows = min(block, n - start)
                    vDSP_vflt8(source.baseAddress! + start * d, 1, &floats, 1, vDSP_Length(rows * d))
                    vDSP_mmul(floats, 1, q, 1, out.baseAddress! + start, 1, vDSP_Length(rows), 1, vDSP_Length(d))
                    start += rows
                }
            }
        }
        var best: [(score: Float, index: Int)] = []
        for i in 0..<n where pages[i] != Self.gone {
            let score = (scores[i] / lengths[i] - shift) * scale[i]
            if score >= floor, !excluding.contains(pages[i]) { best.append((score, i)) }
        }
        best.sort { $0.score > $1.score }
        var hits: [Hit] = [], taken: [Int64: Int] = [:]
        for candidate in best {
            let page = pages[candidate.index]
            guard taken[page, default: 0] < perPage else { continue }
            taken[page, default: 0] += 1
            hits.append(Hit(page: page, passage: passages[candidate.index], score: candidate.score))
            if hits.count == limit { break }
        }
        return hits
    }
}
