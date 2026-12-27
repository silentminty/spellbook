import CoreGraphics

/// Where the photos of "More like this" go: one in the middle, the six closest around it and the next twelve further
/// out. The sizes and places are those of the mockup, scaled as one piece to the space there is.
nonisolated enum SimilarLayout {
    static let near = 6
    static let far = 12
    /// The space the numbers below are made for.
    private static let box = CGSize(width: 360, height: 524)
    private static let middleSide: CGFloat = 140
    private static let nearSide: CGFloat = 84
    private static let farSide: CGFloat = 60
    /// The far places from the middle, the closest first, in pairs that keep the page balanced.
    private static let farCenters: [(CGFloat, CGFloat)] = [
        (-150, -150), (150, -150), (-150, 150), (150, 150), (-50, -232), (50, -232), (-50, 232), (50, 232),
        (-150, -228), (150, -228), (-150, 228), (150, 228),
    ]

    struct Places: Equatable {
        var middle: CGRect
        /// Around the middle, clockwise.
        var near: [CGRect]
        var far: [CGRect]
    }

    /// Places for `count` photos around the middle one, inside `size`. Fewer than six stand evenly around it.
    static func place(count: Int, in size: CGSize) -> Places {
        let scale = max(0, min(size.width / box.width, size.height / box.height, 1.2))
        func square(_ x: CGFloat, _ y: CGFloat, _ side: CGFloat) -> CGRect {
            CGRect(
                x: size.width / 2 + (x - side / 2) * scale, y: size.height / 2 + (y - side / 2) * scale,
                width: side * scale, height: side * scale)
        }
        let around = min(max(count, 0), near)
        // Where the first one stands, in degrees from the right: the ones after it follow at even steps.
        let start: CGFloat =
            switch around {
            case 1: 90
            case 2: 180
            case 4: -135
            case 6: -120
            default: -90
            }
        let nearPlaces = (0..<around).map { i in
            let angle = (start + CGFloat(i) * 360 / CGFloat(around)) * .pi / 180
            return square(135 * cos(angle), 165 * sin(angle), nearSide)
        }
        let further = min(max(count - near, 0), far)
        return Places(
            middle: square(0, 0, middleSide), near: nearPlaces,
            far: farCenters.prefix(further).map { square($0.0, $0.1, farSide) })
    }
}
