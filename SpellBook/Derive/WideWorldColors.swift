import Foundation
import simd

/// The two colors All places takes from a photo: its sky and its ground, deep enough for white words on top.
nonisolated struct WideWorldColors: Equatable, Sendable {
    /// How bright the strongest part of each may be.
    static let skyBrightness = 0.46, groundBrightness = 0.24
    static let night = WideWorldColors(sky: SIMD3(0.10, 0.16, 0.29), ground: SIMD3(0.04, 0.07, 0.13))

    var sky: SIMD3<Double>
    var ground: SIMD3<Double>

    init(sky: SIMD3<Double>, ground: SIMD3<Double>) {
        self.sky = sky
        self.ground = ground
    }

    /// From a small copy of the photo (RGBA, 8 bits each): the average of its upper and of its lower half.
    init?(rgba: [UInt8], width: Int, height: Int) {
        guard width > 0, height > 1, rgba.count >= width * height * 4 else { return nil }
        func average(_ rows: Range<Int>) -> SIMD3<Double> {
            var sum = SIMD3<Double>.zero
            for i in (rows.lowerBound * width)..<(rows.upperBound * width) {
                sum += SIMD3(Double(rgba[i * 4]), Double(rgba[i * 4 + 1]), Double(rgba[i * 4 + 2]))
            }
            return sum / (255 * Double(rows.count * width))
        }
        sky = Self.deepened(average(0..<(height / 2)), to: Self.skyBrightness)
        ground = Self.deepened(average((height / 2)..<height), to: Self.groundBrightness)
    }

    /// An average is grayer than the photo feels, so its color is made stronger; then it is dimmed.
    private static func deepened(_ color: SIMD3<Double>, to brightness: Double) -> SIMD3<Double> {
        let gray = SIMD3(repeating: color.sum() / 3)
        let strong = simd_clamp(gray + (color - gray) * 1.7, .zero, .one)
        return strong * min(1, brightness / max(1e-6, strong.max()))
    }

    /// The mix for photos at these distances from the middle of the screen; nil when none is within `reach`.
    static func blend(_ photos: [(colors: WideWorldColors, distance: Double)], reach: Double) -> WideWorldColors? {
        var mixed = WideWorldColors(sky: .zero, ground: .zero), total = 0.0
        for photo in photos where reach > 0 {
            let near = max(0, 1 - abs(photo.distance) / reach)
            let weight = near * near
            mixed.sky += photo.colors.sky * weight
            mixed.ground += photo.colors.ground * weight
            total += weight
        }
        guard total > 0 else { return nil }
        return WideWorldColors(sky: mixed.sky / total, ground: mixed.ground / total)
    }
}
