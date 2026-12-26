import SwiftUI
import Testing
import UIKit

@testable import immich_native

struct TileFlightPlaceTests {
    private let tile = TileFlightPlace(
        opening: CGRect(x: 16, y: 500, width: 170, height: 160),
        picture: CGRect(x: 16, y: 470, width: 170, height: 227),
        corner: 24, companion: CGRect(x: 100, y: 600, width: 140, height: 108))
    private let page = TileFlightPlace(
        opening: CGRect(x: 0, y: 0, width: 402, height: 640), picture: CGRect(x: -40, y: 0, width: 480, height: 641),
        melt: 250, companion: CGRect(x: 20, y: 600, width: 351, height: 270))

    @Test func itStartsAndEndsWhereItShould() {
        #expect(tile.moved(0, to: page) == tile)
        #expect(tile.moved(1, to: page) == page)
    }

    @Test(arguments: [0, 0.1, 0.25, 0.4, 0.5, 0.6, 0.75, 0.9, 1])
    func thePictureCoversItsOpeningAndKeepsItsShape(amount: Double) {
        let place = tile.moved(amount, to: page)
        #expect(place.picture.insetBy(dx: -0.01, dy: -0.01).contains(place.opening))
        #expect(abs(place.picture.width / place.picture.height - 0.749) < 0.002)
    }

    @Test func whatSticksToThePictureMovesWithIt() {
        let middle = tile.moved(0.5, to: page)
        #expect(abs(tile.carry(tile.picture, to: page).width - page.picture.width) < 0.001)
        #expect(tile.carry(tile.picture, to: middle).origin == middle.picture.origin)
        #expect(tile.carry(tile.opening, to: tile) == tile.opening)
    }

    @Test func thePaceIsSlowAtBothEnds() {
        #expect(TileFlightPlace.eased(0) == 0 && TileFlightPlace.eased(0.5) == 0.5 && TileFlightPlace.eased(1) == 1)
        #expect(TileFlightPlace.eased(0.1) < 0.1 && TileFlightPlace.eased(0.9) > 0.9)
        #expect(TileFlightPlace.part(0.1, from: 0.2, to: 0.6) == 0)
        #expect(TileFlightPlace.part(0.8, from: 0.2, to: 0.6) == 1)
    }
}

/// The two ends are plain views here; the pages underneath are only the router's path.
@MainActor @Suite(.serialized) struct TileFlightTests {
    private let router = Router()
    private let tile = SpellTile()
    private let page = PhotoFlightAnchor()
    private let window: UIWindow
    private let route = Route.byHeart(opening: .standingStill)

    init() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 300, height: 600)
        window.rootViewController = UIViewController()
        window.isHidden = false
        for (anchor, frame) in [
            (tile.anchor, CGRect(x: 20, y: 300, width: 120, height: 110)),
            (page, CGRect(x: 10, y: 60, width: 280, height: 400)),
        ] {
            let view = UIView(frame: frame)
            window.rootViewController?.view.addSubview(view)
            anchor.attach(view)
            anchor.pose = pose("a", in: frame.size)
        }
        window.layoutIfNeeded()
        // A window has no picture of itself until it has been drawn once.
        try await waitUntil { window.snapshotView(afterScreenUpdates: false) != nil }
        router.register(tile, of: .silver)
    }

    private func pose(_ id: String, in size: CGSize) -> PhotoFlightPose {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        }
        return PhotoFlightPose(
            assetID: id, image: image,
            frame: SpinProjector.fillRect(image: image.size, in: CGRect(origin: .zero, size: size)))
    }

    private func waitUntil(_ done: () -> Bool) async throws {
        for _ in 0..<80 where !done() { try await Task.sleep(for: .milliseconds(50)) }
    }

    @Test func thePhotoLandsOnThePage() async throws {
        let before = window.subviews.count
        router.open(route, from: tile)
        #expect(router.paths[.home] == [route])
        #expect(router.tilePhotoAway == "a" && window.subviews.count == before + 1)
        try #require(router.tileFlight).arrive(at: page)
        try await waitUntil { window.subviews.count == before }
        #expect(router.tilePhotoAway == nil && router.tileFlight == nil && window.subviews.count == before)
        #expect(router.paths[.home] == [route])
    }

    @Test func aPageThatNeverShowsThePhotoIsNotHeldUp() async throws {
        let before = window.subviews.count
        router.open(route, from: tile)
        try await waitUntil { window.subviews.count == before }
        #expect(router.tilePhotoAway == nil && router.tileFlight == nil && window.subviews.count == before)
        #expect(router.paths[.home] == [route])
    }

    @Test(arguments: ["a", "b"])
    func thePhotoReturnsAlsoIntoATileThatShowsAnother(shown: String) async throws {
        let before = window.subviews.count
        router.paths[.home] = [route]
        tile.anchor.pose = pose(shown, in: CGSize(width: 120, height: 110))
        router.leave(.silver, from: page, reduceMotion: false)
        #expect(router.tilePhotoAway == "a")
        // A second tap changes nothing.
        router.leave(.silver, from: page, reduceMotion: false)
        try await waitUntil { window.subviews.count == before }
        #expect(router.paths[.home] == [] && router.tilePhotoAway == nil && router.tileFlight == nil)
        #expect(window.subviews.count == before)
    }

    @Test func withoutAPictureItIsAnOrdinaryPushAndPop() {
        tile.anchor.pose = nil
        router.open(route, from: tile)
        #expect(router.tileFlight == nil && router.paths[.home] == [route])
        router.leave(.silver, from: nil, reduceMotion: false)
        #expect(router.tileFlight == nil && router.paths[.home] == [])
    }

    @Test func aTileIsForgottenWithItsCard() {
        autoreleasepool { router.register(SpellTile(), of: .spin) }
        #expect(router.tile(of: .spin) == nil)
        #expect(router.tile(of: .silver) === tile)
    }
}
