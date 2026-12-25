import CoreGraphics
import Testing
@testable import immich_native

struct YearsWindowsTests {
    /// Large, wide and small tiles on 375, 402 and 440 point wide iPhones.
    private static let tiles: [(SpellTileSize, CGSize)] = [343.0, 370, 408].flatMap { width in
        [
            (.large, CGSize(width: width, height: 204)), (.wide, CGSize(width: width, height: 104)),
            (.small, CGSize(width: (width - 12) / 2, height: 160)),
        ]
    }

    /// The room the title takes with its padding, at the usual text size and a large one.
    private static func words(_ size: SpellTileSize) -> [CGSize] {
        switch size {
        case .large: [CGSize(width: 182, height: 62), CGSize(width: 240, height: 80)]
        case .wide: [CGSize(width: 182, height: 56), CGSize(width: 200, height: 68)]
        case .small: [CGSize(width: 160, height: 54), CGSize(width: 160, height: 76)]
        }
    }

    @Test func atAWholeYearTheFrontPhotoFillsTheTileExactly() {
        for (size, tile) in Self.tiles {
            let front = YearsWindows(tile: tile, size: size, words: Self.words(size)[0]).window(ahead: 0)
            #expect(front.frame == CGRect(origin: .zero, size: tile))
            #expect(front.edge == 0)
            #expect(front.opacity == 1)
        }
    }

    @Test func theWindowsStayClearOfTheWordsAndInsideTheTile() {
        for (size, tile) in Self.tiles {
            for words in Self.words(size) {
                let windows = YearsWindows(tile: tile, size: size, words: words)
                let room = CGRect(x: 0, y: tile.height - words.height, width: words.width, height: words.height)
                for ahead in 1...YearsWindows.deepest {
                    let frame = windows.window(ahead: Double(ahead)).frame
                    #expect(!frame.intersects(room), "\(size) \(tile) \(words) \(ahead)")
                    #expect(CGRect(origin: .zero, size: tile).contains(frame), "\(size) \(tile) \(words) \(ahead)")
                }
            }
        }
    }

    @Test func atTheUsualTextSizeTheWindowsAreAlmostHalfAsLarge() {
        for (size, tile) in Self.tiles where tile.width != (343 - 12) / 2 {
            let ratio = YearsWindows(tile: tile, size: size, words: Self.words(size)[0]).ratio
            #expect(ratio > 0.4 && ratio <= 0.46, "\(size) \(tile) \(ratio)")
        }
    }

    @Test func eachWindowIsInsideTheOneAroundIt() {
        for (size, tile) in Self.tiles {
            let windows = YearsWindows(tile: tile, size: size, words: Self.words(size)[0])
            for ahead in 0..<YearsWindows.deepest {
                let outer = windows.window(ahead: Double(ahead))
                let inner = windows.window(ahead: Double(ahead + 1))
                #expect(outer.frame.contains(inner.frame))
                #expect(abs(inner.scale / outer.scale - windows.ratio) < 1e-9)
            }
        }
    }

    @Test func thereAreThreeWindowsAtRestAndAFourthAppearsOnTheWay() {
        let windows = YearsWindows(
            tile: CGSize(width: 370, height: 204), size: .large, words: CGSize(width: 182, height: 62))
        #expect(windows.window(ahead: -1).opacity == 0)
        #expect(windows.window(ahead: -0.5).opacity == 1)
        #expect(windows.window(ahead: 3).opacity == 1)
        #expect(windows.window(ahead: 3.5).opacity == 0.5)
        #expect(windows.window(ahead: 4).opacity == 0)
    }

    @Test func cornersAndEdgesGetSmallerWithTheWindow() {
        let windows = YearsWindows(
            tile: CGSize(width: 370, height: 204), size: .large, words: CGSize(width: 182, height: 62))
        #expect(windows.window(ahead: 0).corner == 26)
        #expect(windows.window(ahead: 1).corner < 26)
        #expect(windows.window(ahead: 8).corner == 2)
        #expect(windows.window(ahead: 0.5).edge == 1.5)
        #expect(windows.window(ahead: 2).edge < 1.5)
        #expect(windows.window(ahead: -0.5).edge == 0)
    }

    @Test func aPullPastTheNewestYearNeverShrinksItsPhoto() {
        #expect(YearsWindows.ahead(of: 0, at: -0.12) == 0)
        #expect(YearsWindows.ahead(of: 1, at: -0.12) == 1.12)
        #expect(YearsWindows.ahead(of: 0, at: 0.5) == -0.5)
        #expect(YearsWindows.ahead(of: 2, at: 2) == 0)
    }

    @Test func oneSwipeIsOneYearAndTheEndsGiveALittle() {
        func position(_ width: Double, from index: Int) -> Double {
            YearsWindows.position(dragging: width, from: index, count: 3, tileWidth: 200)
        }
        #expect(position(70, from: 1) == 1.5)
        #expect(position(-70, from: 1) == 0.5)
        #expect(position(900, from: 1) == 2)
        #expect(position(-900, from: 1) == 0)
        #expect(position(-900, from: 0) == -0.12)
        #expect(position(900, from: 2) == 2.12)
        #expect(YearsWindows.position(dragging: 900, from: 0, count: 1, tileWidth: 200) == 0.12)
    }

    @Test func theWordsChangeHalfway() {
        #expect(YearsWindows.shown(at: 1.49, count: 3) == 1)
        #expect(YearsWindows.shown(at: 1.51, count: 3) == 2)
        #expect(YearsWindows.shown(at: -0.12, count: 3) == 0)
        #expect(YearsWindows.shown(at: 2.12, count: 3) == 2)
        #expect(YearsWindows.shown(at: 0, count: 0) == 0)
    }

    @Test func theTileHoldsTheNewerYearTheFrontAndWhatItsWindowsShow() {
        #expect(YearsWindows.indices(around: 0, count: 10) == 0..<5)
        #expect(YearsWindows.indices(around: 4, count: 10) == 3..<9)
        #expect(YearsWindows.indices(around: 9, count: 10) == 8..<10)
        #expect(YearsWindows.indices(around: 0, count: 1) == 0..<1)
        #expect(YearsWindows.indices(around: 0, count: 0).isEmpty)
    }

    @Test func thePhotosASwipeBringsForwardAreSharp() {
        #expect((0..<6).filter { YearsWindows.isSharp($0, front: 2) } == [1, 2, 3])
    }

    @Test func aPhotoIsAsLargeAsItTakesToFillTheTile() {
        let tile = CGSize(width: 300, height: 200)
        #expect(YearsWindows.pixels(ratio: 1.5, tile: tile, displayScale: 3) == 900)
        #expect(YearsWindows.pixels(ratio: 0.75, tile: tile, displayScale: 3) == 1200)
        #expect(YearsWindows.pixels(ratio: 3, tile: tile, displayScale: 1) == 600)
        #expect(YearsWindows.pixels(ratio: 0, tile: tile, displayScale: 1) == 300)
    }
}
