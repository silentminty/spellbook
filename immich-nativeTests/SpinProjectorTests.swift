import CoreGraphics
import Foundation
import Testing
@testable import immich_native

struct SpinProjectorTests {
    @Test func phoneLayoutUsesTheMockupCoordinates() {
        // The 390 × 844 screen has 54 pt above the content and 96 pt for the bottom safe area and bar.
        let layout = SpinProjector.Layout(size: CGSize(width: 390, height: 694), top: 0, isPad: false)
        #expect(layout.wall == CGRect(x: 14, y: 0, width: 362, height: 420))
        #expect(layout.tray == CGRect(x: 19.5, y: 450, width: 351, height: 270))
        #expect(layout.beamStart == CGPoint(x: 195, y: 490))
        #expect(layout.beamHalfWidth == 9)
    }

    @Test func padLayoutCentersAndCapsTheWallAndTray() {
        let layout = SpinProjector.Layout(size: CGSize(width: 1100, height: 1250), top: 12, isPad: true)
        #expect(layout.wall.midX == 550)
        #expect(layout.wall.width == 620)
        #expect(abs(layout.wall.height / layout.wall.width - 420.0 / 362) < 0.0001)
        #expect(layout.tray.midX == 550)
        #expect(layout.tray.width == 480)

        let short = SpinProjector.Layout(size: CGSize(width: 900, height: 460), top: 12, isPad: true)
        let trayBottom = short.tray.minY + short.tray.width / SpinProjector.traySize.width * SpinProjector.trayBottom
        #expect(abs(trayBottom - 460) < 0.0001)
        #expect(short.wall.width < layout.wall.width)
    }

    @Test func tileTrayUsesThePhoneMockupAndFollowsTheCornerOnIPad() {
        let sizes: [(SpellTileSize, CGSize, CGPoint, CGFloat)] = [
            (.large, CGSize(width: 350, height: 204), CGPoint(x: 160, y: 116), 0.5),
            (.wide, CGSize(width: 350, height: 104), CGPoint(x: 206, y: 44), 0.38),
            (.small, CGSize(width: 169, height: 160), CGPoint(x: 84, y: 100), 0.36),
        ]
        for (tile, phone, origin, scale) in sizes {
            let tray = SpinProjector.tileTray(tile, size: phone)
            #expect(tray.origin == origin)
            #expect(tray.size == CGSize(width: 390 * scale, height: 300 * scale))

            let pad = CGSize(width: phone.width + 55, height: phone.height + 100)
            #expect(SpinProjector.tileTray(tile, size: pad) == tray.offsetBy(dx: 55, dy: 100))
        }
    }

    @Test func slidesCoverTheLibraryAndWrapInBothDirections() throws {
        let sampled = SpinProjector.dayIndices(count: 100_000)
        #expect(sampled.count == 56)
        #expect(sampled.first == 0)
        #expect(sampled.last == 99_999)
        #expect(sampled == sampled.sorted())
        #expect(Set(SpinProjector.dayIndices(count: 2)) == [0, 1])
        #expect(Set(SpinProjector.dayIndices(count: 1)) == [0])
        #expect(SpinProjector.dayIndices(count: 0).isEmpty)
        #expect(SpinProjector.backSlide(at: 0) == SpinProjector.backSlide(at: 56))
        #expect(SpinProjector.backSlide(at: 0) == SpinProjector.backSlide(at: -56))
        #expect(SpinProjector.backSlide(at: 1) == SpinProjector.backSlide(at: 0) - 1)

        let slides = SpinProjector.slides(at: -0.5)
        #expect(slides.count == 56)
        #expect(slides.map(\.depth) == slides.map(\.depth).sorted())
        #expect(slides.first?.index == 42)
        #expect(slides.last?.index == 14)
        let first = try #require(slides.first(where: { $0.index == 0 }))
        #expect(
            first.corners == [
                CGPoint(x: 311, y: 158), CGPoint(x: 371, y: 158),
                CGPoint(x: 371, y: 128), CGPoint(x: 311, y: 128),
            ])
        let front = try #require(slides.last)
        #expect(front.corners[0].y - front.corners[3].y == 36)
        #expect(SpinProjector.slideFrame(lift: 1) == CGRect(x: 166, y: 36, width: 58, height: 50))
        #expect(SpinProjector.slideFrame(lift: 0) == CGRect(x: 166, y: 62, width: 58, height: 50))
    }

    @Test func faceCropKeepsTheWallCoveredWhenTheFaceIsNearAnEdge() {
        let wall = CGRect(x: 0, y: 0, width: 362, height: 420)
        let image = CGSize(width: 840, height: 420)
        let left = SpinProjector.fillRect(image: image, in: wall, focus: CGPoint(x: 0.07, y: 0.5))
        let right = SpinProjector.fillRect(image: image, in: wall, focus: CGPoint(x: 0.93, y: 0.5))
        #expect(left.minX == wall.minX)
        #expect(right.maxX == wall.maxX)
        #expect(left.contains(wall) && right.contains(wall))
        let center = SpinProjector.fillRect(image: image, in: wall, focus: CGPoint(x: 0.7, y: 0.5))
        #expect(abs(center.minX + 0.7 * center.width - wall.midX) < 0.0001)
    }

    @Test func tilePhotoCanPositionTheFaceAboveTheTitle() {
        let tile = CGRect(x: 0, y: 0, width: 350, height: 104)
        let focus = CGPoint(x: 0.5, y: 0.6)
        let anchor = CGPoint(x: 0.5, y: 0.35)
        let crop = SpinProjector.fillRect(
            image: CGSize(width: 350, height: 350), in: tile, focus: focus, anchor: anchor)
        #expect(crop.contains(tile))
        #expect(abs(crop.minY + focus.y * crop.height - anchor.y * tile.height) < 0.0001)
    }

    @Test func motionEasesAcross73SlidesAndKeepsMovingWhileWaiting() {
        #expect(SpinMotion.lampOff == 0.1)
        #expect(SpinMotion.run == 0.8)
        #expect(SpinMotion.lampOn == 0.25)
        let steps = [0, SpinMotion.beamOn, SpinMotion.sharpen, SpinMotion.captionOn, SpinMotion.reveal]
        #expect(steps == steps.sorted())
        #expect(SpinMotion.lampOff + SpinMotion.run + SpinMotion.reveal < 1.5)
        #expect(SpinMotion.tileLampOff + SpinMotion.tileRun + SpinMotion.tileReveal < 0.9)
        #expect(SpinMotion.travel(elapsed: SpinMotion.tileRun, direction: 1, run: SpinMotion.tileRun) == 73)
        #expect(SpinMotion.travel(elapsed: 0, direction: 1) == 0)
        #expect(SpinMotion.travel(elapsed: 0.4, direction: 1) == 73 * 0.875)
        #expect(SpinMotion.travel(elapsed: 0.8, direction: 1) == 73)
        #expect(SpinMotion.travel(elapsed: 0.8, direction: -1) == -73)
        #expect(SpinMotion.travel(elapsed: 0.95, direction: 1) > 73)
        #expect(SpinMotion.travel(elapsed: 1.8, direction: 1) > SpinMotion.travel(elapsed: 0.95, direction: 1))
    }

    @Test func ignoresSmallOrVerticalDragsAndThrottlesTicks() {
        #expect(SpinMotion.direction(horizontal: 19, vertical: 0) == nil)
        #expect(SpinMotion.direction(horizontal: -21, vertical: 22) == nil)
        #expect(SpinMotion.direction(horizontal: -20, vertical: 2) == 1)
        #expect(SpinMotion.direction(horizontal: 20, vertical: 2) == -1)
        #expect(SpinMotion.dragTurn(horizontal: -351, width: 351) == 56)
        #expect(!SpinMotion.shouldTick(previousSlide: 0, slide: 1, sinceLastTick: 0.054))
        #expect(!SpinMotion.shouldTick(previousSlide: 1, slide: 1, sinceLastTick: 0.1))
        #expect(SpinMotion.shouldTick(previousSlide: 0, slide: 1, sinceLastTick: 0.055))
    }
}
