import MapKit
import Testing
import UIKit
@testable import immich_native

/// Hosts the real map, because MapKit decides itself what a visible rect and a margin mean.
@MainActor struct AtlasMapTests {
    private func window(_ size: CGSize) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.isHidden = false
        return window
    }

    @Test(arguments: [
        CGSize(width: 390, height: 844), CGSize(width: 844, height: 390), CGSize(width: 1112, height: 834),
    ])
    func theNativeMapLinesUpWithTheLights(size: CGSize) throws {
        let window = try window(size)
        defer { window.isHidden = true }
        let page = AtlasPage(bounds: window.bounds, isPad: size.width > 1000)
        let map = AtlasMap(frame: window.bounds)
        window.addSubview(map)
        for scale in [4_500.0, 20_000, 900_000, AtlasCamera.streetScale] {
            for center in [
                GeoPoint(lat: 45.4, lon: 9.2), GeoPoint(lat: -17, lon: 179.999), GeoPoint(lat: 64, lon: -150),
            ] {
                let camera = page.constrain(AtlasCamera(center: center, scale: scale), mapFrame: window.bounds)
                map.display(page: page, camera: camera, bottomInset: 100)
                for offset in [CGPoint(x: -150, y: -140), .zero, CGPoint(x: 150, y: 120)] {
                    let point = try #require(camera.projection.coordinate(at: offset))
                    let light = page.point(offset, at: scale)
                    let native = map.map.convert(
                        CLLocationCoordinate2D(latitude: point.lat, longitude: point.lon), toPointTo: map)
                    #expect(
                        abs(native.x - light.x) < 1.5 && abs(native.y - light.y) < 1.5,
                        "scale \(scale) center \(center) light \(light) map \(native)")
                }
            }
        }
        map.alpha = 1
        // Apple's label sits above the margin and gets its taps; the rest of the map takes none.
        #expect(map.hitTest(CGPoint(x: 85, y: size.height - 115), with: nil) != nil)
        #expect(map.hitTest(CGPoint(x: size.width / 2, y: size.height - 115), with: nil) == nil)
        #expect(map.hitTest(CGPoint(x: 85, y: size.height - 60), with: nil) == nil)
    }

    @Test func leavingDuringTheOpeningTurnKeepsHomeInTheCenter() throws {
        let window = try window(CGSize(width: 390, height: 844))
        defer { window.isHidden = true }
        let pipeline = ImagePipeline(
            cacheName: "tests-\(UUID().uuidString)", thumbnailPath: { "/assets/\($0)/thumbnail" }
        ) { _, _ in
            throw URLError(.notConnectedToInternet)
        }
        let scene = AtlasScene(pipeline: pipeline)
        scene.frame = window.bounds
        window.addSubview(scene)
        let home = GeoPoint(lat: 40, lon: -100)
        scene.update(
            library: nil, revision: 0, isPad: false, insets: .zero, titleHeight: 0, reduceMotion: false,
            voiceOver: false,
            reset: 0, homeCenter: home, selected: nil, panelWidth: 0, peopleLift: 0)
        #expect(abs((scene.savedCamera?.center.lon ?? home.lon) - home.lon) > 1)  // partway through the turn
        scene.setActive(false)
        #expect(scene.savedCamera?.center == home)
    }
}
