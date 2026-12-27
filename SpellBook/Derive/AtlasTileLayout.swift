import CoreGraphics
import Foundation

nonisolated struct AtlasTileLayout {
    static let turnDuration = 0.95

    let origin: CGPoint
    let radius: Double
    private let lightScale: Double

    init(size: SpellTileSize, bounds: CGRect) {
        let design: (width: Double, height: Double, x: Double, y: Double, radius: Double) =
            switch size {
            case .large: (350, 204, 226, 150, 150)
            case .wide: (350, 104, 268, 92, 92)
            case .small: (169, 160, 100, 108, 92)
            }
        let horizontal = bounds.width / design.width, vertical = bounds.height / design.height
        let scale = min(horizontal, vertical)
        origin = CGPoint(x: bounds.minX + design.x * horizontal, y: bounds.minY + design.y * vertical)
        radius = design.radius * scale
        lightScale = size == .large ? 1 : 0.8
    }

    private init(origin: CGPoint, radius: Double, lightScale: Double) {
        self.origin = origin
        self.radius = radius
        self.lightScale = lightScale
    }

    /// `amount` of the way from the tile to where `page` shows the whole earth.
    func moved(_ amount: Double, to page: AtlasPage) -> AtlasTileLayout {
        // The page draws its lights about half as large again.
        AtlasTileLayout(
            origin: CGPoint(
                x: origin.x + (page.origin.x - origin.x) * amount, y: origin.y + (page.origin.y - origin.y) * amount),
            radius: radius + (page.earthRadius - radius) * amount,
            lightScale: lightScale + (1.46 - lightScale) * amount)
    }

    static func camera(at place: GeoPoint) -> AtlasCamera {
        AtlasCamera(center: GeoPoint(lat: 0.55 * place.lat, lon: place.lon))
    }

    func lightDiameter(count: Int) -> Double { (3.5 + 2.7 * log10(Double(count) + 1)) * lightScale }
}
