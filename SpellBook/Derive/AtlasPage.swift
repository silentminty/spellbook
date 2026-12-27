import CoreGraphics
import Foundation

/// Where a photo was taken, for the Atlas page that opens there.
nonisolated struct AtlasSpot: Hashable, Sendable {
    let assetID: String
    let place: GeoPoint
    /// Without a town the page stops higher up, so that something can be recognized.
    let hasTown: Bool
    /// How much ground the page shows across, for a place bigger than a town.
    var width: Double? = nil

    private var kilometersAcross: Double { width ?? (hasTown ? 40 : 300) }

    /// The camera over the spot, on a page whose shorter side is `side` points.
    func camera(side: Double) -> AtlasCamera {
        AtlasCamera(center: place, scale: side * Atlas.earthRadius / (kilometersAcross * 1000))
    }
}

/// Geometry shared by the drawn scene, gestures, and the native map underneath the lights.
nonisolated struct AtlasPage {
    let bounds: CGRect
    let isPad: Bool
    var offset: CGPoint = .zero
    var tile: AtlasTileLayout? = nil

    static let panelWidth: CGFloat = 400

    static func usesSidePanel(isPad: Bool, width: CGFloat) -> Bool {
        isPad && width >= 2 * panelWidth
    }

    /// Move the selected point into the uncovered part of the earth at the current scale.
    func camera(revealing point: GeoPoint, from camera: AtlasCamera, in exposed: CGRect) -> AtlasCamera {
        guard exposed.width > 0, exposed.height > 0 else { return camera }
        let visible = exposed.insetBy(dx: min(42, exposed.width / 3), dy: min(42, exposed.height / 3))
        let start = camera.projection.project(point)
        let current = self.point(start.offset, at: camera.scale)
        let target = CGPoint(
            x: max(visible.minX, min(visible.maxX, current.x)),
            y: max(visible.minY, min(visible.maxY, current.y)))
        if start.isVisible && visible.contains(current) { return camera }
        let centered = AtlasCamera(center: point, scale: camera.scale)
        let position = start.isVisible ? target : CGPoint(x: visible.midX, y: visible.midY)
        // Starting from the group itself gives the north-up solver an on-screen point even across the date line.
        let placed = centered.dragged(
            from: centered.projection.project(point).offset, to: offset(position, at: camera.scale))
        return constrain(placed, mapFrame: bounds)
    }

    var origin: CGPoint {
        tile?.origin ?? CGPoint(x: bounds.midX + offset.x, y: bounds.height * (isPad ? 0.5 : 408.0 / 844) + offset.y)
    }

    var earthRadius: Double {
        if let tile { return tile.radius }
        let margin = isPad ? 64.0 : 42.0
        let diameter = min(isPad ? 620 : 348, bounds.width - margin, bounds.height - 100)
        return max(1, diameter / 2)
    }

    func magnification(at scale: Double) -> Double {
        let remaining = max(0, (AtlasCamera.globeEnd - scale) / (AtlasCamera.globeEnd - AtlasCamera.wholeEarthScale))
        return 1 + (earthRadius - AtlasCamera.wholeEarthScale) * remaining / scale
    }

    func offset(_ point: CGPoint, at scale: Double) -> CGPoint {
        let factor = magnification(at: scale)
        return CGPoint(x: (point.x - origin.x) / factor, y: (point.y - origin.y) / factor)
    }

    func viewport(at scale: Double, margin: Double = 0) -> CGRect {
        viewport(in: bounds.insetBy(dx: -margin, dy: -margin), at: scale)
    }

    func viewport(in frame: CGRect, at scale: Double) -> CGRect {
        let factor = magnification(at: scale)
        return CGRect(
            origin: offset(frame.origin, at: scale),
            size: CGSize(width: frame.width / factor, height: frame.height / factor))
    }

    func point(_ offset: CGPoint, at scale: Double) -> CGPoint {
        let factor = magnification(at: scale)
        return CGPoint(x: origin.x + offset.x * factor, y: origin.y + offset.y * factor)
    }

    /// The biggest possible glow radius, including the extra growth down at street level.
    static func lightMargin(libraryCount: Int, scale: Double) -> Double {
        Atlas.Light(id: 0, position: .zero, opacity: 1, count: libraryCount).diameter(at: scale) / 2
    }

    /// Map rect in fractions of the Mercator world. The native map can occupy a different
    /// rectangle from the drawing, as long as both place the same coordinates at the same points.
    func mapRect(in frame: CGRect, camera: AtlasCamera) -> CGRect {
        let center = camera.projection.mercatorCenterInWorld
        let pointsPerWorld = camera.projection.worldWidth
        return CGRect(
            x: center.x + (frame.minX - origin.x) / pointsPerWorld,
            y: center.y + (frame.minY - origin.y) / pointsPerWorld,
            width: frame.width / pointsPerWorld,
            height: frame.height / pointsPerWorld)
    }

    /// Leave enough Mercator latitude for the native map's entire height at the poles.
    /// Introduce the limit during the projection blend to keep the turn continuous.
    func constrain(_ camera: AtlasCamera, mapFrame: CGRect) -> AtlasCamera {
        guard camera.scale > AtlasCamera.globeEnd else { return camera }
        let extent = camera.center.lat >= 0 ? origin.y - mapFrame.minY : mapFrame.maxY - origin.y
        guard extent > 0 else { return camera }
        let latitude = abs(camera.center.lat)
        let scale = max(camera.scale, AtlasCamera.mapStart)
        let maximum = AtlasCamera.maximumLatitude

        func available(at latitude: Double) -> Double {
            let radians = latitude / AtlasProjection.degrees
            return (Double.pi - asinh(tan(radians))) * scale * cos(radians)
        }

        guard available(at: latitude) < extent else { return camera }
        var lower = 0.0
        var upper = maximum
        for _ in 0..<24 {
            let mid = (lower + upper) / 2
            if available(at: mid) >= extent { lower = mid } else { upper = mid }
        }
        let blend = Self.smooth((camera.scale - AtlasCamera.globeEnd) / (AtlasCamera.mapStart - AtlasCamera.globeEnd))
        let limit = maximum + (lower - maximum) * blend
        guard latitude > limit else { return camera }
        let latitudeLimit = camera.center.lat >= 0 ? limit : -limit
        return AtlasCamera(center: GeoPoint(lat: latitudeLimit, lon: camera.center.lon), scale: camera.scale)
    }

    static func mapOpacity(at scale: Double) -> Double {
        smooth((scale - AtlasCamera.mapStart) / (7_000 - AtlasCamera.mapStart))
    }

    static func fly(from start: AtlasCamera, to end: AtlasCamera, progress: Double) -> AtlasCamera {
        between(start, end, smooth(progress))
    }

    static func between(_ start: AtlasCamera, _ end: AtlasCamera, _ t: Double) -> AtlasCamera {
        let longitude = AtlasProjection.wrappedLongitude(end.center.lon - start.center.lon)
        return AtlasCamera(
            center: GeoPoint(
                lat: start.center.lat + (end.center.lat - start.center.lat) * t,
                lon: start.center.lon + longitude * t),
            scale: start.scale * pow(end.scale / start.scale, t))
    }

    /// Zooms from `start` until `end`'s center is in the middle. That place glides there on the screen, so it is in view all
    /// the way, however far `start` is from it.
    static func approach(from start: AtlasCamera, to end: AtlasCamera, progress: Double) -> AtlasCamera {
        let t = smooth(progress)
        let offset = start.projection.project(end.center).offset
        let above = AtlasCamera(center: end.center, scale: start.scale * pow(end.scale / start.scale, t))
        return above.dragged(from: .zero, to: CGPoint(x: offset.x * (1 - t), y: offset.y * (1 - t)))
    }

    static func smooth(_ value: Double) -> Double {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }
}
