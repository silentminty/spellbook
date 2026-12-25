import CoreGraphics
import Foundation
import simd

/// Offsets are in points from the center of the drawing, with north up.
nonisolated struct AtlasCamera: Equatable, Sendable {
    static let wholeEarthScale = 174.0
    static let streetScale = 4_000_000.0
    static let globeEnd = 1_500.0
    static let mapStart = 4_000.0
    // Web Mercator's world ends here. The globe still draws locations all the way to the poles.
    static let maximumLatitude = 85.0511287798066

    let center: GeoPoint
    let scale: Double

    init(center: GeoPoint = GeoPoint(lat: 0, lon: 0), scale: Double = wholeEarthScale) {
        self.center = Self.normalized(center)
        self.scale = min(Self.streetScale, max(Self.wholeEarthScale, scale))
    }

    var projection: AtlasProjection { AtlasProjection(camera: self) }

    func dragged(from start: CGPoint, to end: CGPoint) -> Self {
        zoomed(by: 1, from: start, to: end)
    }

    /// Keeps the same geographic point under the fingers when possible. At a pole or off the edge of
    /// the globe, where a north-up camera cannot always hold the anchor, pan as far as the limits allow.
    func zoomed(by factor: Double, from start: CGPoint, to end: CGPoint) -> Self {
        let target = Self(center: center, scale: scale * factor)
        if target.scale == scale && start == end { return self }
        guard let anchor = projection.coordinate(at: start) else {
            return target.panned(by: CGPoint(x: end.x - start.x, y: end.y - start.y))
        }
        let initial = Self(center: anchor, scale: target.scale).panned(by: end)
        let vector = AtlasProjection.vector(at: anchor)
        let best = AtlasProjection.solve(start: initial.center, target: end, normalize: Self.normalized) {
            Self(center: $0, scale: target.scale).projection.project(anchor, vector: vector).offset
        }
        return Self(center: best, scale: target.scale)
    }

    private func panned(by offset: CGPoint) -> Self {
        let latitude = center.lat + Double(offset.y) / scale * AtlasProjection.degrees
        let longitude =
            center.lon - Double(offset.x) / (scale * cos(center.lat / AtlasProjection.degrees))
            * AtlasProjection.degrees
        return Self(center: GeoPoint(lat: latitude, lon: longitude), scale: scale)
    }

    private static func normalized(_ point: GeoPoint) -> GeoPoint {
        GeoPoint(
            lat: min(maximumLatitude, max(-maximumLatitude, point.lat)),
            lon: AtlasProjection.wrappedLongitude(point.lon))
    }
}

nonisolated struct AtlasProjection: Sendable {
    struct Point: Equatable, Sendable {
        let offset: CGPoint
        let opacity: Double
        var isVisible: Bool { opacity > 0 }
    }

    static let degrees = 180.0 / Double.pi
    private let camera: AtlasCamera
    private let forward: SIMD3<Double>
    private let east: SIMD3<Double>
    private let north: SIMD3<Double>
    private let mercatorCenter: Double
    private let mercatorScale: Double
    private let blend: Double

    init(camera: AtlasCamera) {
        self.camera = camera
        let lat = camera.center.lat / Self.degrees
        let lon = camera.center.lon / Self.degrees
        let cosLat = cos(lat), sinLat = sin(lat), cosLon = cos(lon), sinLon = sin(lon)
        forward = SIMD3(cosLat * cosLon, cosLat * sinLon, sinLat)
        east = SIMD3(-sinLon, cosLon, 0)
        north = SIMD3(-sinLat * cosLon, -sinLat * sinLon, cosLat)
        mercatorScale = camera.scale * cosLat
        mercatorCenter = Self.mercatorY(camera.center.lat)
        blend = Self.smooth((camera.scale - AtlasCamera.globeEnd) / (AtlasCamera.mapStart - AtlasCamera.globeEnd))
    }

    var worldWidth: Double { 2 * .pi * mercatorScale }

    var mercatorCenterInWorld: CGPoint { Self.mercatorPoint(camera.center) }

    static func mercatorPoint(_ point: GeoPoint) -> CGPoint {
        CGPoint(x: (point.lon + 180) / 360, y: 0.5 - mercatorY(point.lat) / (2 * .pi))
    }

    func facing(_ vector: SIMD3<Double>) -> Double { simd_dot(forward, vector) }

    func project(_ point: GeoPoint) -> Point { project(point, vector: Self.vector(at: point)) }

    func project(_ point: GeoPoint, vector: SIMD3<Double>) -> Point {
        if blend == 1 { return Point(offset: mercatorOffset(point), opacity: 1) }
        let facing = simd_dot(forward, vector)
        let opacity = facing >= -1e-12 ? 1 : Self.smooth((blend - 0.75) / 0.25)
        let globe = CGPoint(x: camera.scale * simd_dot(east, vector), y: -camera.scale * simd_dot(north, vector))
        guard blend > 0 else { return Point(offset: globe, opacity: opacity) }
        let flat = mercatorOffset(point)
        return Point(
            offset: CGPoint(
                x: globe.x + (flat.x - globe.x) * blend,
                y: globe.y + (flat.y - globe.y) * blend), opacity: opacity)
    }

    private func mercatorOffset(_ point: GeoPoint) -> CGPoint {
        CGPoint(
            x: mercatorScale * Self.wrappedLongitude(point.lon - camera.center.lon) / Self.degrees,
            y: mercatorScale * (mercatorCenter - Self.mercatorY(point.lat)))
    }

    func coordinate(at offset: CGPoint) -> GeoPoint? {
        let x = Double(offset.x) / camera.scale, y = -Double(offset.y) / camera.scale
        let squaredRadius = x * x + y * y
        if blend == 0 {
            guard squaredRadius <= 1 + 1e-12 else { return nil }
            return Self.coordinate(of: east * x + north * y + forward * sqrt(max(0, 1 - squaredRadius)))
        }
        let flat = GeoPoint(
            lat: atan(sinh(mercatorCenter - Double(offset.y) / mercatorScale)) * Self.degrees,
            lon: Self.wrappedLongitude(camera.center.lon + Double(offset.x) / mercatorScale * Self.degrees))
        if blend == 1 {
            guard abs(offset.x) <= worldWidth / 2 + 1e-8,
                abs(flat.lat) <= AtlasCamera.maximumLatitude + 1e-8
            else { return nil }
            return flat
        }
        let coordinate = Self.solve(
            start: flat, target: offset,
            normalize: {
                GeoPoint(lat: min(90, max(-90, $0.lat)), lon: Self.wrappedLongitude($0.lon))
            }
        ) { project($0).offset }
        let p = project(coordinate)
        return p.isVisible && hypot(p.offset.x - offset.x, p.offset.y - offset.y) < 0.001 ? coordinate : nil
    }

    /// Conservative bounds for a subtree on the sphere. The chord bounds the two orthographic
    /// coordinates, and its spherical cap bounds the corresponding Mercator rectangle.
    func mayIntersect(_ viewport: CGRect, at point: GeoPoint, vector: SIMD3<Double>, radius: Double) -> Bool {
        if blend <= 0.75 && simd_dot(forward, vector) + radius < -1e-12 { return false }

        let globeX = camera.scale * simd_dot(east, vector)
        let globeY = -camera.scale * simd_dot(north, vector)
        let spread = camera.scale * radius
        if blend == 0 {
            return globeX + spread >= viewport.minX && globeX - spread <= viewport.maxX
                && globeY + spread >= viewport.minY && globeY - spread <= viewport.maxY
        }

        let angle = 2 * asin(min(1, radius / 2))
        let latitude = point.lat / Self.degrees
        let longitude = Self.wrappedLongitude(point.lon - camera.center.lon) / Self.degrees
        let halfWidth = abs(latitude) + angle >= .pi / 2 ? .pi : asin(min(1, sin(angle) / cos(latitude)))
        let crossesSeam = abs(longitude) + halfWidth >= .pi
        let left = mercatorScale * (crossesSeam ? -.pi : longitude - halfWidth)
        let right = mercatorScale * (crossesSeam ? .pi : longitude + halfWidth)
        let top = mercatorScale * (mercatorCenter - Self.mercatorY(point.lat + angle * Self.degrees))
        let bottom = mercatorScale * (mercatorCenter - Self.mercatorY(point.lat - angle * Self.degrees))
        return (1 - blend) * (globeX + spread) + blend * right >= viewport.minX
            && (1 - blend) * (globeX - spread) + blend * left <= viewport.maxX
            && (1 - blend) * (globeY + spread) + blend * bottom >= viewport.minY
            && (1 - blend) * (globeY - spread) + blend * top <= viewport.maxY
    }

    static func vector(at point: GeoPoint) -> SIMD3<Double> {
        let lat = point.lat / degrees, lon = point.lon / degrees
        let radius = cos(lat)
        return SIMD3(radius * cos(lon), radius * sin(lon), sin(lat))
    }

    static func coordinate(of vector: SIMD3<Double>) -> GeoPoint {
        GeoPoint(
            lat: atan2(vector.z, hypot(vector.x, vector.y)) * degrees,
            lon: wrappedLongitude(atan2(vector.y, vector.x) * degrees))
    }

    static func wrappedLongitude(_ longitude: Double) -> Double {
        let wrapped = longitude.truncatingRemainder(dividingBy: 360)
        if wrapped >= 180 { return wrapped - 360 }
        return wrapped < -180 ? wrapped + 360 : wrapped
    }

    private static func mercatorY(_ latitude: Double) -> Double {
        let bounded = min(AtlasCamera.maximumLatitude, max(-AtlasCamera.maximumLatitude, latitude))
        return asinh(tan(bounded / degrees))
    }

    private static func smooth(_ value: Double) -> Double {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }

    /// Newton steps backed off whenever they increase the screen error. Used for the blended inverse
    /// and for moving the camera center while keeping a geographic anchor under the fingers.
    static func solve(
        start: GeoPoint, target: CGPoint, normalize: (GeoPoint) -> GeoPoint, project: (GeoPoint) -> CGPoint
    ) -> GeoPoint {
        var point = normalize(start)
        var p = project(point)
        let h = 1e-5
        for _ in 0..<16 {
            let dx = Double(target.x - p.x), dy = Double(target.y - p.y)
            let error = dx * dx + dy * dy
            if error < 1e-12 { break }

            // Take derivatives toward the equator so they stay nonzero at the latitude limits.
            let stepLat = point.lat >= 0 ? -h : h
            let a = project(GeoPoint(lat: point.lat + stepLat, lon: point.lon))
            let b = project(GeoPoint(lat: point.lat, lon: point.lon + h))
            let ax = Double(a.x - p.x) / stepLat, ay = Double(a.y - p.y) / stepLat
            let bx = Double(b.x - p.x) / h, by = Double(b.y - p.y) / h
            let determinant = ax * by - ay * bx
            guard determinant.isFinite, abs(determinant) > 1e-12 else { break }
            let lat = (dx * by - dy * bx) / determinant
            let lon = (ax * dy - ay * dx) / determinant
            var fraction = 1.0
            var improved = false
            for _ in 0..<10 {
                let candidate = normalize(GeoPoint(lat: point.lat + lat * fraction, lon: point.lon + lon * fraction))
                let q = project(candidate)
                let x = Double(target.x - q.x), y = Double(target.y - q.y)
                if x * x + y * y < error {
                    point = candidate
                    p = q
                    improved = true
                    break
                }
                fraction *= 0.5
            }
            if !improved { break }
        }
        return point
    }
}
