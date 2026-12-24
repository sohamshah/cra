import CoreGraphics
import Foundation
import Testing
@testable import CraCore

@Suite struct BlasLookTests {
    /// WCAG's contrast of two "#RRGGBB".
    private func contrast(_ a: BlasLook.Tone, _ b: BlasLook.Tone, dark: Bool) -> Double {
        func light(_ tone: BlasLook.Tone) -> Double {
            let n = Int(tone.hex(dark: dark).dropFirst(), radix: 16)!
            let c = [n >> 16, n >> 8 & 255, n & 255].map { v -> Double in let s = Double(v) / 255; return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4) }
            return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
        }
        let (x, y) = (light(a), light(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    @Test(arguments: [false, true]) func everyTextIsReadableOnEveryGround(dark: Bool) {
        for ground in [BlasLook.Tone.canvas, .surface, .paper, .hover] {
            #expect(contrast(.ink, ground, dark: dark) >= 7)
            #expect(contrast(.muted, ground, dark: dark) >= 4.5)
            #expect(contrast(.accent, ground, dark: dark) >= 4.5)
        }
        // Edges of things to press, lines of the graph and a sign on the clay are shapes: 3 to 1.
        for ground in [BlasLook.Tone.canvas, .surface, .paper] {
            #expect(contrast(.controlLine, ground, dark: dark) >= 3)
            #expect(contrast(.focalFill, ground, dark: dark) >= 3)
        }
        #expect(contrast(.onFocal, .focalFill, dark: dark) >= 3)
    }

    @Test func aViewsNameFitsItsWidth() {
        #expect(BlasLook.Size.title(width: 400) == 36)
        #expect(BlasLook.Size.title(width: 900) == 50)
        #expect(BlasLook.Size.title(width: 3000) == 60)
    }

    @Test func eachKindHasAShapeOfItsOwnInItsSquare() {
        #expect(Set(BlasShape.allCases.map { $0.paths[0] }).count == BlasShape.allCases.count)
        for shape in BlasShape.allCases {
            for path in [shape.outline, shape.detail] {
                #expect(!path.isEmpty && CGRect(x: 2.5, y: 2.5, width: 19, height: 19).contains(path.boundingBoxOfPath), "\(shape)")
            }
        }
    }

    @Test func theMarkIsWholeAtBothSizes() {
        #expect(BlasFossil.box.contains(BlasFossil.full.boundingBoxOfPath))
        #expect(BlasFossil.smallBox.contains(BlasFossil.small.boundingBoxOfPath))
        // Cut for 24 points and less, drawn in full above; upright whichever way y counts.
        #expect(BlasFossil.drawing(side: 24).box == BlasFossil.smallBox && BlasFossil.drawing(side: 25).box == BlasFossil.box)
        let room = CGRect(x: 10, y: 20, width: 64, height: 40)
        for up in [false, true] {
            let path = BlasFossil.path(in: room, up: up)
            #expect(room.contains(path.boundingBoxOfPath))
            // It stands on its foot.
            let foot = CGPoint(x: room.midX, y: up ? room.minY + 7 : room.maxY - 7)
            #expect(path.contains(foot))
        }
    }
}

@Suite struct BlasArtTests {
    private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../resources/brand/blas")
    private func art(_ name: String) throws -> BlasArt { try #require(BlasArt(svg: Data(contentsOf: Self.folder.appendingPathComponent(name + ".svg")))) }

    @Test func aPathReadsAsSVGDoes() {
        func box(_ d: String) -> CGRect { BlasPath.path(d).boundingBoxOfPath }
        #expect(box("M1 2L3 2 3 5z") == CGRect(x: 1, y: 2, width: 2, height: 3))
        #expect(box("m1,2 2,0v3h-2") == CGRect(x: 1, y: 2, width: 2, height: 3))
        // A sign and a second point part two numbers.
        #expect(box("M.5.5l1.5-1") == CGRect(x: 0.5, y: -0.5, width: 1.5, height: 1))
        // A smooth curve carries the bend before it on, mirrored.
        let wave = BlasPath.path("M0 0Q5 10 10 0T20 0").boundingBoxOfPath
        #expect(abs(wave.minY + 5) < 0.01 && abs(wave.maxY - 5) < 0.01 && wave.maxX == 20)
        #expect(BlasPath.path("nonsense").isEmpty)
    }

    @Test(arguments: [("atlas-engraving", 100, 800), ("journal-leaves", 65, 278), ("lockup", 5, 1776)]) func theKitsDrawingsAreAllThere(name: String, parts: Int, width: Int) throws {
        let art = try art(name)
        #expect(art.parts.count == parts && art.box.width == CGFloat(width))
        #expect(art.parts.allSatisfy { !$0.path.isEmpty && ($0.width == nil) == (name == "lockup") })
    }

    @Test func theUnfilledSlipHidesTheLinesBehindIt() throws {
        let art = try art("blank-slip")
        #expect(art.hole?.contains(CGPoint(x: 260, y: 170)) == true && art.hole?.contains(CGPoint(x: 20, y: 20)) == false)
        #expect(art.parts.contains(where: \.isMasked) && art.parts.contains { !$0.isMasked })
    }

    @Test func theLockupStartsWithTheMark() throws {
        let art = try art("lockup")
        let mark = try #require(art.parts.first).path.boundingBoxOfPath
        #expect(art.parts.dropFirst().allSatisfy { $0.path.boundingBoxOfPath.minX > mark.midX })
        #expect(art.box.insetBy(dx: -1, dy: -1).contains(mark))
    }
}

@Suite struct BlasOpeningTests {
    @Test func aStampALightAndTheClayThatStays() {
        let start = BlasOpening.frame(at: 0), middle = BlasOpening.frame(at: 0.41), end = BlasOpening.frame(at: BlasOpening.length)
        #expect(start.relief > 0.5 && start.beam == 0 && start.clayX == 210 && !start.isSettled)
        #expect(middle.beam > 0.7 && middle.lightX > start.lightX && middle.clayX > 210 && middle.clayX < 340)
        #expect(end.isSettled && end.relief == 0 && end.beam == 0 && end.clayX == 340)
    }

    @Test func theCoverComesInAfterItOrAtEscape() {
        #expect(BlasOpening.intro(at: 0.5, skippedAt: nil).cover == .hidden)
        #expect(BlasOpening.intro(at: 0.5, skippedAt: nil).show == 1)
        // Never both to be read at once.
        for t in stride(from: 1.0, through: 1.5, by: 0.02) {
            let frame = BlasOpening.intro(at: t, skippedAt: nil)
            #expect(min(frame.show, frame.cover.title) < 0.1)
        }
        let end = BlasOpening.intro(at: BlasOpening.introLength, skippedAt: nil)
        #expect(end.ended && end.cover == .shown && end.show == 0 && end.stage == 0)
        let skipping = BlasOpening.intro(at: 0.5, skippedAt: 0.3)
        #expect(!skipping.ended && skipping.cover.title > 0 && skipping.show < 1)
        #expect(BlasOpening.intro(at: 0.3 + FirstLaunchIntro.skipFade, skippedAt: 0.3).ended)
    }
}
