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
        if kept.count > 60_000 { kept.removeAll(keepingCapacity: true) }
        kept[word] = .some(found)
        return found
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
    private var pages: [Int64] = []
    private var passages: [Int64] = []
    /// The mean direction: every text shares some of it, and what is left after taking it away tells texts apart.
    private var mean = [Float](repeating: 0, count: Embedder.dimension)
    /// 1 / length of each vector once centred, in the stored bytes' scale.
    private var scale: [Float] = []

    public init() {}
    public var count: Int { pages.count }

    public init(_ entries: [(page: Int64, passage: Int64, vector: Data)]) {
        let d = Embedder.dimension
        let good = entries.filter { $0.vector.count == d }
        bytes.reserveCapacity(good.count * d)
        for entry in good {
            entry.vector.withUnsafeBytes { bytes.append(contentsOf: $0.bindMemory(to: Int8.self)) }
            pages.append(entry.page)
            passages.append(entry.passage)
        }
        guard !good.isEmpty else { return }
        var total = [Float](repeating: 0, count: d)
        var row = [Float](repeating: 0, count: d)
        var lengths = [Float](repeating: 0, count: good.count)
        for i in good.indices {
            read(i, into: &row)
            var squares: Float = 0
            vDSP_svesq(row, 1, &squares, vDSP_Length(d))
            lengths[i] = max(squares.squareRoot(), 1e-6)
            var weight = 1 / lengths[i]
            vDSP_vsma(row, 1, &weight, total, 1, &total, 1, vDSP_Length(d))
        }
        // Centring a handful of texts would subtract what they are about.
        if good.count >= 20 {
            var by = 1 / Float(good.count)
            vDSP_vsmul(total, 1, &by, &mean, 1, vDSP_Length(d))
        }
        scale = [Float](repeating: 0, count: good.count)
        for i in good.indices {
            read(i, into: &row)
            var weight = 1 / lengths[i]
            vDSP_vsmul(row, 1, &weight, &row, 1, vDSP_Length(d))
            vDSP_vsub(mean, 1, row, 1, &row, 1, vDSP_Length(d))
            var squares: Float = 0
            vDSP_svesq(row, 1, &squares, vDSP_Length(d))
            scale[i] = 1 / max(squares.squareRoot(), 1e-3)
        }
        self.lengths = lengths
    }

    private var lengths: [Float] = []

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
        for i in 0..<n {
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
