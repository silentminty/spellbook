import CoreGraphics

/// The hole a page opens through on iPad, over its object on Home and on its way to the whole window.
nonisolated struct PadHoleShape: Equatable, Sendable {
    var center: CGPoint
    var size: CGSize
    var corner: CGFloat
    /// In degrees.
    var tilt: Double

    /// The round part of a drawing, on the sheet the drawing is made on.
    private static func circle(of object: TableObject) -> (sheet: CGSize, center: CGPoint, diameter: CGFloat)? {
        switch object {
        case .spell(.passport): (CGSize(width: 190, height: 220), CGPoint(x: 95, y: 92), 152)
        case .spell(.impossibleDay): (CGSize(width: 200, height: 254), CGPoint(x: 100, y: 160), 156)
        case .spell(.silver): (CGSize(width: 120, height: 150), CGPoint(x: 60, y: 90), 92)
        default: nil
        }
    }

    /// Over an object, as big as the lamp has made it: a circle over the globe, the watch and the locket, and the
    /// object's own turned rectangle for the others.
    static func over(_ place: SpellTable.Place, scale: CGFloat) -> PadHoleShape {
        let lit: CGFloat = 1.05
        guard let circle = circle(of: place.object) else {
            let size = CGSize(width: place.size.width * lit, height: place.size.height * lit)
            return PadHoleShape(center: place.center, size: size, corner: 22 * scale, tilt: place.tilt)
        }
        let unit = min(place.size.width / circle.sheet.width, place.size.height / circle.sheet.height) * lit
        let x = (circle.center.x - circle.sheet.width / 2) * unit
        let y = (circle.center.y - circle.sheet.height / 2) * unit
        let angle = place.tilt * .pi / 180
        let center = CGPoint(
            x: place.center.x + x * cos(angle) - y * sin(angle), y: place.center.y + x * sin(angle) + y * cos(angle))
        let diameter = circle.diameter * unit
        return PadHoleShape(
            center: center, size: CGSize(width: diameter, height: diameter), corner: diameter / 2, tilt: 0)
    }

    /// Over something upright on Bento, a tile or a button, with its corners.
    static func over(_ frame: CGRect, corner: CGFloat) -> PadHoleShape {
        PadHoleShape(center: CGPoint(x: frame.midX, y: frame.midY), size: frame.size, corner: corner, tilt: 0)
    }

    var isCircle: Bool { size.width == size.height && corner >= size.width / 2 }

    /// The same shape, grown until nothing of `bounds` is outside it.
    func covering(_ bounds: CGRect) -> PadHoleShape {
        let middle = CGPoint(x: bounds.midX, y: bounds.midY)
        guard isCircle else { return PadHoleShape(center: middle, size: bounds.size, corner: 0, tilt: 0) }
        let diameter = hypot(bounds.width, bounds.height)
        return PadHoleShape(
            center: middle, size: CGSize(width: diameter, height: diameter), corner: diameter / 2, tilt: 0)
    }

    /// `part` of the way to `end`.
    func moved(_ part: Double, to end: PadHoleShape) -> PadHoleShape {
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * part }
        return PadHoleShape(
            center: CGPoint(x: mix(center.x, end.center.x), y: mix(center.y, end.center.y)),
            size: CGSize(width: mix(size.width, end.size.width), height: mix(size.height, end.size.height)),
            corner: mix(corner, end.corner), tilt: tilt + (end.tilt - tilt) * part)
    }

    var path: CGPath {
        let rect = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
        let radius = max(0, min(corner, size.width / 2, size.height / 2))
        var transform = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: tilt * .pi / 180)
        return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: &transform)
    }
}
