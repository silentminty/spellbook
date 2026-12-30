import CoreGraphics
import Foundation
import Testing
@testable import SpellBook

struct ByHeartWallTests {
    private static let pages: [(size: CGSize, outside: ByHeartWall.Outside)] = [
        (CGSize(width: 402, height: 778), .init(top: 62)),  // iPhone
        (CGSize(width: 375, height: 647), .init(top: 20)),  // a small iPhone
        (CGSize(width: 750, height: 382), .init(leading: 62, trailing: 62)),  // iPhone on its side
        (CGSize(width: 834, height: 1150), .init(top: 24)),  // iPad upright
        (CGSize(width: 1194, height: 790), .init(top: 24)),  // iPad on its side
        (CGSize(width: 590, height: 790), .init(top: 24)),  // half an iPad
        (CGSize(width: 1376, height: 988), .init(top: 24)),  // a large iPad
    ]
    private static let mixed: [Double] = (0..<14).map { $0.isMultiple(of: 2) ? 0.75 : 1.333 }

    @Test func nothingOverlapsOnAnyPageWhateverTheShapes() {
        let shapes: [[Double]] = [
            Self.mixed, Array(repeating: 0.5, count: 14), Array(repeating: 1.78, count: 14),
            Array(repeating: 5, count: 14),
        ]
        for page in Self.pages {
            for ratio in [0.46, 0.75, 1, 1.333, 1.78, 6] {
                for others in shapes {
                    let wall = ByHeartWall(size: page.size, outside: page.outside, ratio: ratio, others: others)
                    #expect(wall.others.count == ByHeartWall.capacity(page.size))
                    let frames = [wall.large.frame] + wall.others.map(\.frame)
                    let caption = CGRect(
                        x: wall.large.frame.minX, y: wall.large.frame.maxY, width: wall.large.frame.width,
                        height: ByHeartWall.below)
                    for (index, frame) in frames.enumerated() {
                        #expect(frame.width > 20 && frame.height > 20)
                        for other in frames[(index + 1)...] {
                            #expect(!frame.insetBy(dx: 0.5, dy: 0.5).intersects(other), "\(page.size) \(ratio)")
                        }
                        #expect(!frame.insetBy(dx: 0.5, dy: 0.5).intersects(caption), "\(page.size) \(ratio)")
                    }
                }
            }
        }
    }

    @Test func theLargePhotoKeepsItsShapeAndStaysOnThePageAboveTheBar() {
        for page in Self.pages {
            for ratio in [0.6, 0.75, 1, 1.333, 1.78] {
                let wall = ByHeartWall(size: page.size, outside: page.outside, ratio: ratio, others: Self.mixed)
                let photo = wall.large.photo
                #expect(abs(photo.width / photo.height - ratio) < 0.001)
                #expect(CGRect(origin: .zero, size: page.size).contains(wall.large.frame))
                #expect(
                    abs(wall.large.frame.midX - page.size.width / 2) < 0.001 && wall.heart.x == wall.large.frame.midX)
                #expect(wall.large.frame.maxY + ByHeartWall.below <= page.size.height - ByHeartWall.barHeight + 0.001)
                #expect(wall.captionTop > wall.heart.y)
            }
        }
        // A panorama is cropped a little instead of becoming a thin line.
        let panorama = ByHeartWall(size: CGSize(width: 402, height: 778), ratio: 6, others: []).large.photo
        #expect(abs(panorama.width / panorama.height - 2.4) < 0.001)
    }

    @Test func aFullWallRunsOffTheEdges() {
        let page = Self.pages[0]
        let phone = ByHeartWall(size: page.size, outside: page.outside, ratio: 1.333, others: Self.mixed)
        let frames = phone.others.map(\.frame)
        #expect(frames.contains { $0.minX < 0 } && frames.contains { $0.maxX > page.size.width })
        #expect(frames.contains { $0.minY < -page.outside.top })
        let wide = Self.pages[4]
        let pad = ByHeartWall(size: wide.size, outside: wide.outside, ratio: 1.333, others: Self.mixed)
        #expect(pad.others.map(\.frame).contains { $0.minX < 0 && $0.maxX > 0 })
    }

    @Test func fewFavoritesHangOnBothSidesWithoutStretching() {
        let wall = ByHeartWall(
            size: CGSize(width: 1194, height: 790), ratio: 0.75, others: [0.75, 1.333, 0.75, 1.333])
        #expect(wall.others.count == 4)
        #expect(wall.others.count { $0.frame.midX < wall.large.frame.minX } == 2)
        #expect(wall.others.count { $0.frame.midX > wall.large.frame.maxX } == 2)
        // At most a fifth taller than their own shape.
        #expect(wall.others[0].frame.height <= wall.others[0].frame.width / 0.75 * 1.2 + 0.001)
        #expect(ByHeartWall(size: CGSize(width: 402, height: 778), ratio: 1, others: []).others.isEmpty)
    }

    @Test func aPhotoWithoutAKnownShapeCountsAsSquare() {
        let wall = ByHeartWall(size: CGSize(width: 1194, height: 790), ratio: .nan, others: [0, .infinity])
        #expect(abs(wall.large.photo.width - wall.large.photo.height) < 0.001)
        #expect(wall.others.allSatisfy { $0.frame.height.isFinite && $0.frame.height > 0 })
    }
}
