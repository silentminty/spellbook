import CoreGraphics

/// "More like this": the six closest photos around the middle one, then smaller photos further out.
nonisolated enum SimilarLayout {
    case phone, pad

    private static let near = 6
    var limit: Int { Self.near + (self == .pad ? 18 : 12) }

    struct Places: Equatable {
        var middle: CGRect
        /// Around the middle, clockwise.
        var near: [CGRect]
        var far: [CGRect]
    }

    /// Places for `count` photos around the middle one, inside `size`. Fewer than six stand evenly around it.
    func place(count: Int, in size: CGSize) -> Places {
        let around = min(max(count, 0), Self.near)
        // On iPad the long axis follows the window. Spread the centers along it without stretching the photos.
        let wide = self == .pad && size.width > size.height
        let box: CGSize =
            switch self {
            case .phone: CGSize(width: 360, height: 524)
            case .pad: wide ? CGSize(width: 880, height: 620) : CGSize(width: 720, height: 880)
            }
        let scale = max(0, min(size.width / box.width, size.height / box.height, self == .pad ? 1 : 1.2))
        let xScale = wide ? size.width / box.width : scale
        let yScale = self == .pad && !wide ? size.height / box.height : scale

        func square(_ x: CGFloat, _ y: CGFloat, _ side: CGFloat) -> CGRect {
            CGRect(
                x: size.width / 2 + x * xScale - side / 2, y: size.height / 2 + y * yScale - side / 2,
                width: side, height: side)
        }

        // The first angle in degrees from the right. The others follow at even steps.
        let start: CGFloat =
            switch around {
            case 1: 90
            case 2: 180
            // Turned a quarter, one of three has to be above the middle photo, or the other two touch it.
            case 3 where wide: 180
            case 4: -135
            case 6: -120
            default: -90
            }
        let radiusX: CGFloat = self == .phone ? 135 : (wide ? 189 : 210)
        let radiusY: CGFloat = self == .phone ? 165 : 254
        let nearSide = (self == .pad ? 130 : 84) * scale
        let nearPlaces = (0..<around).map { index in
            let angle = (start + CGFloat(index) * 360 / CGFloat(around)) * .pi / 180
            let x = radiusX * cos(angle)
            let y = radiusY * sin(angle)
            if wide { return square(-y, x, nearSide) }
            return square(x, y, nearSide)
        }
        // In a small window use the gaps to keep the outer photos tappable. Their centers are at least 110 apart.
        let farSide = self == .pad ? min(110 * scale, max(44, 92 * scale)) : 60 * scale
        let centers = self == .phone ? Self.phoneCenters : (wide ? Self.wideCenters : Self.tallCenters)
        return Places(
            middle: square(0, 0, (self == .pad ? 220 : 140) * scale), near: nearPlaces,
            far: centers.prefix(max(0, count - Self.near)).map { square($0.0, $0.1, farSide) })
    }

    /// The far places from the middle, the closest first, in pairs that keep the page balanced.
    private static let phoneCenters: [(CGFloat, CGFloat)] = [
        (-150, -150), (150, -150), (-150, 150), (150, 150), (-50, -232), (50, -232), (-50, 232), (50, 232),
        (-150, -228), (150, -228), (-150, 228), (150, 228),
    ]

    private static let tallCenters: [(CGFloat, CGFloat)] = [
        (-304, -110), (304, 110), (304, -110), (-304, 110),
        (-304, -238), (304, 238), (304, -238), (-304, 238),
        (0, -384), (0, 384), (-130, -384), (130, 384), (130, -384), (-130, 384),
        (-260, -384), (260, 384), (260, -384), (-260, 384),
    ]

    private static let wideCenters: [(CGFloat, CGFloat)] = [
        (-128, -250), (128, 250), (128, -250), (-128, 250),
        (-246, -250), (246, 250), (246, -250), (-246, 250),
        (-384, 0), (384, 0), (-384, -110), (384, 110), (384, -110), (-384, 110),
        (-384, -220), (384, 220), (384, -220), (-384, 220),
    ]
}
