import SwiftUI
import Testing
import UIKit

@testable import immich_native

/// The flights that carry a drawing. The two ends are plain views here.
@MainActor @Suite(.serialized) struct TileSceneFlightTests {
    private final class Drawing: UIView, TileScene {
        var spreads: [Double] = []
        var ends: (tile: CGRect, page: CGRect) = (.zero, .zero)

        func draw(_ spread: Double, tile: CGRect, page: CGRect) {
            spreads.append(spread)
            ends = (tile, page)
        }
    }

    private let router = Router()
    private let tile = SpellTile()
    private let page = PhotoFlightAnchor()
    private let window: UIWindow
    private let route = Route.palette(year: 2026)
    private let tileFrame = CGRect(x: 20, y: 300, width: 120, height: 110)
    private let pageFrame = CGRect(x: 10, y: 60, width: 280, height: 400)

    init() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 300, height: 600)
        window.rootViewController = UIViewController()
        window.isHidden = false
        for (anchor, frame) in [(tile.anchor, tileFrame), (page, pageFrame)] {
            let view = UIView(frame: frame)
            window.rootViewController?.view.addSubview(view)
            anchor.attach(view)
        }
        window.layoutIfNeeded()
        try await waitUntil { window.snapshotView(afterScreenUpdates: false) != nil }
        router.register(tile, of: .colorOfYear)
    }

    private func waitUntil(_ done: () -> Bool) async throws {
        for _ in 0..<80 where !done() { try await Task.sleep(for: .milliseconds(50)) }
    }

    private var isOver: Bool { router.tileSceneFlight == nil && router.tileSceneAway == nil }

    @Test func itOpensFromTheTileToThePage() async throws {
        let before = window.subviews.count, drawing = Drawing()
        router.open(route, of: .colorOfYear, from: tile) { drawing }
        try #require(router.tileSceneFlight).arrive(at: page)
        try await waitUntil { window.subviews.count == before }
        #expect(isOver && window.subviews.count == before)
        #expect(router.paths[.home] == [route])
        #expect(drawing.spreads.first == 0 && drawing.spreads.last == 1)
        #expect(drawing.spreads == drawing.spreads.sorted())
        #expect(drawing.ends.tile == tileFrame && drawing.ends.page == pageFrame)
    }

    @Test func itReturnsIntoTheTile() async throws {
        let before = window.subviews.count, drawing = Drawing()
        router.paths[.home] = [route]
        router.leave(.colorOfYear, from: page, reduceMotion: false) { _ in drawing }
        // A second tap changes nothing.
        router.leave(.colorOfYear, from: page, reduceMotion: false) { _ in Drawing() }
        try await waitUntil { window.subviews.count == before }
        #expect(isOver && router.paths[.home] == [])
        #expect(drawing.spreads.first == 1 && drawing.spreads.last == 0)
        #expect(drawing.ends.tile == tileFrame && drawing.ends.page == pageFrame)
    }

    @Test func aPageThatNeverAnswersIsNotHeldUp() async throws {
        let before = window.subviews.count
        router.open(route, of: .colorOfYear, from: tile) { Drawing() }
        try await waitUntil { window.subviews.count == before }
        #expect(isOver && window.subviews.count == before && router.paths[.home] == [route])
    }

    @Test func withoutADrawingItIsAnOrdinaryPushAndPop() {
        router.open(route, of: .colorOfYear, from: tile) { nil }
        #expect(isOver && router.paths[.home] == [route])
        router.leave(.colorOfYear, from: page, reduceMotion: false) { _ in nil }
        #expect(isOver && router.paths[.home] == [])
    }

    @Test func everyFaceHasATileOfItsOwn() {
        let ana = SpellTile(), leo = SpellTile()
        router.register(ana, of: .peopleOverTime, part: "ana")
        router.register(leo, of: .peopleOverTime, part: "leo")
        #expect(router.tile(of: .peopleOverTime, part: "ana") === ana)
        #expect(router.tile(of: .peopleOverTime, part: "leo") === leo)
        #expect(router.tile(of: .peopleOverTime) == nil)
    }

    @Test func theTurningPhotoKnowsWhatIsInItsMiddle() {
        let motion = WideWorldTile.Motion(size: .large, width: 350, height: 204, ratio: 4, isSphere: false)
        let view = WideWorldTurningView(frame: CGRect(x: 0, y: 0, width: 350, height: 204))
        let image = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 10)).image { _ in }
        view.show(image, id: "a", motion: motion, running: false, still: false)
        #expect(abs(view.middle - 0.5) < 0.001 && view.photo?.id == "a")
    }
}

struct AtlasFlightLayoutTests {
    @Test(arguments: SpellTileSize.allCases)
    func theEarthGoesFromTheTileToItsPlaceOnThePage(size: SpellTileSize) {
        let tile = AtlasTileLayout(size: size, bounds: CGRect(x: 16, y: 500, width: 350, height: 160))
        let page = AtlasPage(bounds: CGRect(x: 0, y: 0, width: 402, height: 874), isPad: false)
        let start = tile.moved(0, to: page), end = tile.moved(1, to: page)
        #expect(start.origin == tile.origin && start.radius == tile.radius)
        #expect(start.lightDiameter(count: 9) == tile.lightDiameter(count: 9))
        #expect(abs(end.radius - page.earthRadius) < 0.001)
        #expect(abs(end.origin.x - page.origin.x) < 0.001 && abs(end.origin.y - page.origin.y) < 0.001)
        for count in [1, 40, 5000] {
            let own = Atlas.Light(id: 0, position: .zero, opacity: 1, count: count).diameter(growth: 1)
            #expect(abs(end.lightDiameter(count: count) - own) < own * 0.05)
        }
    }
}
