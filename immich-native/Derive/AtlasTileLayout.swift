import CoreGraphics
import Foundation

nonisolated struct AtlasTileLayout {
    static let turnDuration = 0.95
    static let photoDuration = 0.45

    let origin: CGPoint
    let radius: Double
    let photoDiameter: Double
    private let lightScale: Double
    private let bounds: CGRect

    init(size: SpellTileSize, bounds: CGRect) {
        let design: (width: Double, height: Double, x: Double, y: Double, radius: Double, photo: Double) = switch size {
        case .large: (350, 204, 226, 150, 150, 62)
        case .wide: (350, 104, 268, 92, 92, 46)
        case .small: (169, 160, 100, 108, 92, 48)
        }
        self.bounds = bounds
        let horizontal = bounds.width / design.width, vertical = bounds.height / design.height
        let scale = min(horizontal, vertical)
        origin = CGPoint(x: bounds.minX + design.x * horizontal, y: bounds.minY + design.y * vertical)
        radius = design.radius * scale
        photoDiameter = design.photo * min(1, scale)
        lightScale = size == .large ? 1 : 0.8
    }

    static func camera(at place: GeoPoint) -> AtlasCamera {
        AtlasCamera(center: GeoPoint(lat: 0.55 * place.lat, lon: place.lon))
    }

    static func approach(to place: GeoPoint) -> AtlasCamera {
        camera(at: GeoPoint(lat: place.lat, lon: place.lon - 39))
    }

    func lightDiameter(count: Int) -> Double { (3.5 + 2.7 * log10(Double(count) + 1)) * lightScale }

    /// The tile crops the earth. Keep the selected light and its photo inside that crop.
    func photoCenter(_ point: CGPoint, progress: Double = 1) -> CGPoint {
        let inset = photoDiameter / 2 + 4
        let x = max(bounds.minX + inset, min(point.x, bounds.maxX - inset))
        let y = max(bounds.minY + inset, min(point.y, bounds.maxY - inset))
        return CGPoint(x: point.x + (x - point.x) * progress, y: point.y + (y - point.y) * progress)
    }
}
