import CoreGraphics
@testable import CraCore
import Testing

/// The drawings made from reading (BlasStrata): the same numbers give the same lines, and they stay where they belong.
@Suite struct BlasStrataTests {
    @Test func aCoreIsTheSameEveryTime() {
        let core = BlasCore(width: 172)
        for rock in BlasRock.allCases {
            let (once, again) = (core.pattern(rock, from: 20, to: 90, seed: 5), core.pattern(rock, from: 20, to: 90, seed: 5))
            #expect(once.lines == again.lines && once.dots == again.dots)
            let box = once.lines.isEmpty ? once.dots.boundingBox : once.lines.boundingBox
            #expect(!box.isNull && box.minX > -8 && box.maxX < core.width + 8, "\(rock) leaves the core")
        }
    }

    /// A layer's floor is the ceiling of the one it lies on, so both are drawn from one seed and meet without a gap.
    @Test func layersMeet() {
        let core = BlasCore(width: 172), low = core.contact(60, seed: 9, rough: 2.4), high = core.contact(0, seed: 9, rough: 2.4)
        #expect(zip(low, high).allSatisfy { abs($0.x - $1.x) < 0.001 && abs($0.y - $1.y - 60) < 0.001 })
        #expect(low.first!.x == 0 && low.last!.x == core.width)
        #expect(core.contact(0, seed: 1) != core.contact(0, seed: 2))
        // Level at its sides, hanging in the middle.
        let level = core.contact(10, seed: 1, rough: 0)
        #expect(abs(level[0].y - 10) < 0.001 && abs(level[22].y - 10 - core.sag) < 0.001)
    }

    @Test func aShellHasAChamberForEachMonth() throws {
        let box = CGRect(x: 0, y: 0, width: 196, height: 196)
        #expect(BlasShell(counts: [], in: box) == nil && BlasShell(counts: [0, 0], in: box) == nil)
        // It starts with the first month that has pages; one without any after that is a line.
        let shell = try #require(BlasShell(counts: [0, 3, 0, 12, 1], in: box))
        #expect(shell.chambers.map(\.isLine) == [false, true, false, false])
        #expect(box.insetBy(dx: -1, dy: -1).contains(shell.box))
        // With its mouth, which stands out from the last whorl.
        #expect(box.insetBy(dx: -1, dy: -1).contains(shell.outline.boundingBox))
        let widths = shell.chambers.map { $0.to - $0.from }
        #expect(widths[2] > widths[0] && widths[0] > widths[3])
        for chamber in shell.chambers where !chamber.isLine {
            let shape = shell.shape(chamber).boundingBox
            #expect(shell.chamber(at: CGPoint(x: shape.midX, y: shape.midY)) != nil)
        }
        #expect(shell.chamber(at: CGPoint(x: -20, y: -20)) == nil)
        // Many years still fit their square.
        let old = try #require(BlasShell(counts: Array(repeating: 4, count: 240), in: box))
        #expect(box.insetBy(dx: -1, dy: -1).contains(old.box))
    }

    @Test func aLossIsOnlyWhatDoesNotCome() {
        #expect(BlasLoss(status: -106) == .offline && BlasLoss(status: 404) == .gone && BlasLoss(status: 410) == .gone)
        #expect([-105, -102, -118, 500, 503, 451].allSatisfy { BlasLoss(status: $0) == .failed })
        // Stopped by the user or a filter, wants a sign-in, or came after all.
        #expect([-3, -10, -20, -27, 0, 200, 304, 401, 403, 429].allSatisfy { BlasLoss(status: $0) == nil })
    }

    @Test func theGlazesHaveNames() {
        let page = SpaceColorPresets.glaze
        #expect(page.colors.count == 9 && Set(page.colors).count == 9)
        #expect(page.colors.allSatisfy { $0.range(of: "^#[0-9A-F]{6}$", options: .regularExpression) != nil })
        #expect((0..<9).map(page.name) == ["Chalk", "Ash", "Celadon", "Chun", "Shino", "Terracotta", "Iron red", "Cobalt", "Tenmoku"])
        // Cra itself keeps Arc's pages.
        #expect(!ForkIdentity.wearsItsLook && SpaceColorPresets.pages.count == SpaceColorPresets.arcs.count)
    }

    @Test func theNewPagesHaveAddresses() {
        #expect(BlasAddress("blas://layers")?.page == .layers)
        #expect(BlasAddress(BlasAddress(.copy, id: 12).url) == BlasAddress(.copy, id: 12))
    }
}
