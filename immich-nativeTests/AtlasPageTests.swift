import CoreGraphics
import Foundation
import Testing
@testable import immich_native

struct AtlasPageTests {
    @Test func openingEarthMatchesPhoneAndPadLayouts() {
        let phone = AtlasPage(bounds: CGRect(x: 0, y: 0, width: 390, height: 844), isPad: false)
        let pad = AtlasPage(bounds: CGRect(x: 0, y: 0, width: 1024, height: 1112), isPad: true)
        #expect(phone.origin == CGPoint(x: 195, y: 408))
        #expect(phone.earthRadius == 174)
        #expect(pad.origin == CGPoint(x: 512, y: 556))
        #expect(pad.earthRadius == 310)
        #expect(pad.point(CGPoint(x: 174, y: 0), at: AtlasCamera.wholeEarthScale) == CGPoint(x: 822, y: 556))
        #expect(pad.magnification(at: AtlasCamera.mapStart) == 1)
    }

    @Test func theThreeTileSizesShareThePageProjectionAtTheirMockupMeasurements() {
        let examples: [(SpellTileSize, CGSize, CGPoint, Double, Double)] = [
            (.large, CGSize(width: 350, height: 204), CGPoint(x: 226, y: 150), 150, 62),
            (.wide, CGSize(width: 350, height: 104), CGPoint(x: 268, y: 92), 92, 46),
            (.small, CGSize(width: 169, height: 160), CGPoint(x: 100, y: 108), 92, 48),
        ]
        for (size, dimensions, origin, radius, diameter) in examples {
            let bounds = CGRect(origin: .zero, size: dimensions)
            let tile = AtlasTileLayout(size: size, bounds: bounds)
            let page = AtlasPage(bounds: bounds, isPad: false, tile: tile)
            let scale = AtlasCamera.wholeEarthScale
            #expect(page.origin == origin)
            #expect(abs(page.point(CGPoint(x: scale, y: 0), at: scale).x - (origin.x + radius)) < 0.00001)
            #expect(tile.photoDiameter == diameter)
            let lightWidth = (3.5 + 2.7 * log10(100.0)) * (size == .large ? 1 : 0.8)
            #expect(tile.lightDiameter(count: 99) == lightWidth)
        }
    }

    @Test func theTileTiltsAndKeepsACroppedSouthernPhotoVisible() {
        let bounds = CGRect(x: 0, y: 0, width: 350, height: 104)
        let tile = AtlasTileLayout(size: .wide, bounds: bounds)
        let page = AtlasPage(bounds: bounds, isPad: false, tile: tile)
        let place = GeoPoint(lat: -80, lon: 179)
        let camera = AtlasTileLayout.camera(at: place)
        #expect(camera.center.lat == -44)
        let projected = camera.projection.project(place)
        #expect(projected.isVisible)
        let point = page.point(projected.offset, at: camera.scale)
        #expect(point.y > bounds.maxY)
        #expect(tile.photoCenter(point, progress: 0) == point)
        #expect(abs(tile.photoCenter(point).y + tile.photoDiameter / 2 - (bounds.maxY - 4)) < 0.00001)
    }

    @Test func thePhotoPanelUsesTheRightSideOnlyWithRoomForTheMap() {
        #expect(!AtlasPage.usesSidePanel(isPad: false, width: 844))
        #expect(!AtlasPage.usesSidePanel(isPad: true, width: 799))
        #expect(AtlasPage.usesSidePanel(isPad: true, width: 800))
        #expect(AtlasPage.panelWidth == 400)
        #expect(AtlasPage.sheetHeight(available: 750, dockHeight: 56, expanded: false) == 450)
        #expect(AtlasPage.sheetHeight(available: 750, dockHeight: 56, expanded: true) == 572)
        #expect(AtlasPage.sheetHeight(available: 300, dockHeight: 56, expanded: false) < 300)
    }

    @Test func revealingAGroupKeepsTheZoomAndUsesTheUncoveredMap() {
        let page = AtlasPage(bounds: CGRect(x: 0, y: 0, width: 390, height: 844), isPad: false,
                             offset: CGPoint(x: 0, y: -222))
        let exposed = CGRect(x: 0, y: 128, width: 390, height: 116)
        let point = GeoPoint(lat: 38, lon: -179.7)
        for scale in [AtlasCamera.wholeEarthScale, AtlasCamera.mapStart, AtlasCamera.streetScale] {
            let camera = AtlasCamera(center: GeoPoint(lat: 40, lon: 179.7), scale: scale)
            let shifted = page.camera(revealing: point, from: camera, in: exposed)
            #expect(shifted.scale == camera.scale)
            let projection = shifted.projection.project(point)
            #expect(projection.isVisible)
            #expect(exposed.contains(page.point(projection.offset, at: scale)))
        }
    }

    @Test func lightViewportIncludesGlowsAcrossTheScreenEdge() {
        let page = AtlasPage(bounds: CGRect(x: 0, y: 0, width: 390, height: 844), isPad: false)
        let scale = AtlasCamera.streetScale
        let margin = AtlasPage.lightMargin(libraryCount: 100_000, scale: scale)
        let point = page.offset(CGPoint(x: -margin + 0.01, y: 400), at: scale)
        #expect(!page.viewport(at: scale).contains(point))
        #expect(page.viewport(at: scale, margin: margin).contains(point))
    }

    @Test(arguments: [
        CGSize(width: 390, height: 844),
        CGSize(width: 844, height: 390),
        CGSize(width: 1024, height: 1112),
        CGSize(width: 1112, height: 1024),
    ])
    func mapFrameMatchesTheLightProjectionAtEveryMapScale(size: CGSize) throws {
        let page = AtlasPage(bounds: CGRect(origin: .zero, size: size), isPad: size.width >= 1024)
        let frame = CGRect(x: 0, y: 0, width: size.width, height: size.height - 100)
        for scale in [AtlasCamera.mapStart, 7_000, AtlasCamera.streetScale] {
            let camera = AtlasCamera(center: GeoPoint(lat: 68, lon: 179.999), scale: scale)
            let point = try #require(camera.projection.coordinate(at: CGPoint(x: 81, y: -58)))
            let mercator = AtlasProjection.mercatorPoint(point)
            let rect = page.mapRect(in: frame, camera: camera)
            let x = mercator.x < rect.minX ? mercator.x + 1 : mercator.x
            let mapPoint = CGPoint(x: frame.minX + (x - rect.minX) / rect.width * frame.width,
                                   y: frame.minY + (mercator.y - rect.minY) / rect.height * frame.height)
            let light = page.point(camera.projection.project(point).offset, at: scale)
            #expect(abs(mapPoint.x - light.x) < 0.00001)
            #expect(abs(mapPoint.y - light.y) < 0.00001)
        }
    }

    @Test func mapCameraLeavesRoomForTheViewportAtBothPoles() {
        let page = AtlasPage(bounds: CGRect(x: 0, y: 0, width: 1024, height: 1112), isPad: true)
        let frame = CGRect(x: 0, y: 0, width: 1024, height: 1012)
        for latitude in [-AtlasCamera.maximumLatitude, AtlasCamera.maximumLatitude] {
            let globe = AtlasCamera(center: GeoPoint(lat: latitude, lon: 0), scale: AtlasCamera.globeEnd)
            #expect(page.constrain(globe, mapFrame: frame) == globe)
            let flat = AtlasCamera(center: globe.center, scale: AtlasCamera.mapStart)
            let bounded = page.constrain(flat, mapFrame: frame)
            let rect = page.mapRect(in: frame, camera: bounded)
            #expect(rect.minY >= 0)
            #expect(rect.maxY <= 1)
            #expect(page.constrain(bounded, mapFrame: frame) == bounded)
        }
    }

    @Test func flightTakesTheShortWayAcrossTheDateLine() {
        let start = AtlasCamera(center: GeoPoint(lat: 0, lon: 170), scale: 17_400)
        let end = AtlasCamera(center: GeoPoint(lat: 20, lon: -170))
        let middle = AtlasPage.fly(from: start, to: end, progress: 0.5)
        #expect(abs(middle.center.lon) == 180)
        #expect(middle.center.lat == 10)
        #expect(middle.scale == 1740)
        #expect(AtlasPage.mapOpacity(at: AtlasCamera.mapStart) == 0)
        #expect(AtlasPage.mapOpacity(at: 5_500) == 0.5)
        #expect(AtlasPage.mapOpacity(at: 7_000) == 1)
    }

    @Test func bundledCoastlineDecodesLandAndBorders() async throws {
        let land = try #require(await AtlasLand.bundled.value)
        #expect(land.coast.count == 501)
        #expect(land.borders.count == 181)
        #expect(land.coast.contains { $0.vertices.count > $0.coarse.count })
    }
}
