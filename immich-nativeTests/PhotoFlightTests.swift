import SwiftUI
import Testing
import UIKit
@testable import immich_native

@MainActor struct PhotoFlightTests {
    private let image = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30)).image { context in
        UIColor.red.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
    }

    private var pose: PhotoFlightPose {
        PhotoFlightPose(assetID: "a", image: image, frame: CGRect(x: -100, y: 0, width: 533, height: 400))
    }

    private func window() throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 300, height: 600)
        window.backgroundColor = .blue
        window.rootViewController = UIViewController()
        window.isHidden = false
        window.layoutIfNeeded()
        return window
    }

    private func waitUntil(_ done: () -> Bool) async throws {
        for _ in 0..<60 where !done() { try await Task.sleep(for: .milliseconds(50)) }
    }

    @Test func tileStaysEmptyUntilThePhotoLands() async throws {
        let window = try window()
        let anchor = PhotoFlightAnchor(), source = UIView(frame: CGRect(x: 20, y: 60, width: 260, height: 400))
        let cell = LibraryCell(frame: CGRect(x: 100, y: 200, width: 80, height: 80))
        window.addSubview(source)
        window.addSubview(cell)
        anchor.attach(source)
        anchor.pose = pose
        // A window has no picture of itself until it has been drawn once.
        try await waitUntil { window.snapshotView(afterScreenUpdates: false) != nil }
        let before = window.subviews.count
        // The page has moved on to another photo.
        #expect(PhotoFlight(assetID: "b", from: anchor, leaving: .color(.black)) == nil)
        let flight = try #require(PhotoFlight(assetID: "a", from: anchor, cornerRadius: 6, leaving: .color(.black)))
        #expect(window.subviews.count == before + 1)
        flight.land(in: cell)
        #expect(cell.waitsForPhoto && flight.isOver)
        try await waitUntil { window.subviews.count == before }
        #expect(!cell.waitsForPhoto && window.subviews.count == before)
    }

    @Test func givesUpWhenTheGridNeverArrives() async throws {
        let window = try window()
        let anchor = PhotoFlightAnchor(), source = UIView(frame: CGRect(x: 20, y: 60, width: 260, height: 400))
        window.addSubview(source)
        anchor.attach(source)
        anchor.pose = pose
        // A window has no picture of itself until it has been drawn once.
        try await waitUntil { window.snapshotView(afterScreenUpdates: false) != nil }
        let before = window.subviews.count
        let flight = try #require(
            PhotoFlight(
                assetID: "a", from: anchor, cornerRadius: 6, leaving: .color(.black),
                patience: .milliseconds(50)))
        try await waitUntil { window.subviews.count == before }
        #expect(flight.isOver && window.subviews.count == before)
    }

    @Test func theViewerClosesBehindTheFlightAndAllPhotosTakesIt() async throws {
        let window = try window()
        let anchor = PhotoFlightAnchor(), source = UIView(frame: CGRect(x: 20, y: 60, width: 260, height: 400))
        window.addSubview(source)
        anchor.attach(source)
        anchor.pose = pose
        // A window has no picture of itself until it has been drawn once.
        try await waitUntil { window.snapshotView(afterScreenUpdates: false) != nil }
        let photo = Asset(
            id: "a", fileCreatedAt: LocalClock.date(year: 2026, month: 12, day: 20), localOffsetHours: 0,
            isImage: true, ratio: 1, isFavorite: false, isTrashed: false)
        let router = Router()
        router.openViewer([photo], at: 0)
        let flight = try #require(PhotoFlight(assetID: "a", from: anchor, leaving: .color(.black)))

        router.closeViewer(flying: flight, to: photo)
        #expect(router.viewer == nil && router.paths[.home, default: []].isEmpty)

        router.viewerDidDismiss()
        #expect(router.paths[.home] == [.allPhotos] && router.allPhotosAsset?.id == "a")
        #expect(router.takePhotoFlight(for: "a") === flight)
        flight.giveUp()
    }

    @Test func aPageThatIsNotOnScreenHasNoFlight() {
        let anchor = PhotoFlightAnchor()
        anchor.pose = pose
        #expect(PhotoFlight(assetID: "a", from: anchor, cornerRadius: 6, leaving: .color(.black)) == nil)
    }

    @Test func aReusedTileIsVisible() {
        let cell = LibraryCell(frame: CGRect(x: 0, y: 0, width: 80, height: 80))
        cell.waitsForPhoto = true
        cell.prepareForReuse()
        #expect(!cell.waitsForPhoto && cell.contentView.alpha == 1)
    }
}
