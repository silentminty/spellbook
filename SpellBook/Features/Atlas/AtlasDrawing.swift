import UIKit
import simd

/// The sky, the sea and the rim. Filling the whole screen with gradients is too slow for every frame,
/// so each is painted once and the layers only move and scale with the camera.
final class AtlasSpace: UIView {
    private let stars = CALayer()
    private let globe = CALayer()
    private var starSize = CGSize.zero

    private static let sea = AtlasBackdrop.gradient([0x0D1730, 0x060A18])
    private static let rim = AtlasBackdrop.gradient([0x608CFF, 0x608CFF], alphas: [0.42, 0])

    private static let sky: [(point: CGPoint, size: CGFloat, alpha: CGFloat)] = {
        var random = SeededGenerator(seed: 906)
        return (0..<100).map { _ in
            (
                CGPoint(x: Double.random(in: 0...1, using: &random), y: Double.random(in: 0...1, using: &random)),
                Double.random(in: 0.6...1.7, using: &random), Double.random(in: 0.08...0.32, using: &random)
            )
        }
    }()

    /// A globe of radius 600 with its rim, which reaches 1.2 times the radius.
    private static let globeImage: UIImage = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let radius = 600.0, center = CGPoint(x: 720, y: 720)
        return UIGraphicsImageRenderer(size: CGSize(width: 1440, height: 1440), format: format).image { renderer in
            let context = renderer.cgContext
            context.drawRadialGradient(
                rim, startCenter: center, startRadius: radius, endCenter: center, endRadius: radius * 1.2, options: [])
            context.addEllipse(
                in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            context.clip()
            let highlight = CGPoint(x: center.x - radius * 0.26, y: center.y - radius * 0.36)
            context.drawRadialGradient(
                sea, startCenter: highlight, startRadius: 0, endCenter: highlight, endRadius: radius * 1.32,
                options: [.drawsAfterEndLocation])
        }
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = AtlasBackdrop.sky
        globe.contents = Self.globeImage.cgImage
        layer.addSublayer(stars)
        layer.addSublayer(globe)
    }

    required init?(coder: NSCoder) { nil }

    func display(page: AtlasPage, camera: AtlasCamera) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if starSize != page.bounds.size {
            starSize = page.bounds.size
            stars.frame = page.bounds
            let count =
                page.tile == nil ? Self.sky.count : min(Self.sky.count, Int(starSize.width * starSize.height / 2_500))
            stars.contents =
                UIGraphicsImageRenderer(size: starSize).image { renderer in
                    for star in Self.sky.prefix(count) {
                        renderer.cgContext.setFillColor(UIColor.white.withAlphaComponent(star.alpha).cgColor)
                        renderer.cgContext.fillEllipse(
                            in: CGRect(
                                x: star.point.x * starSize.width, y: star.point.y * starSize.height,
                                width: star.size, height: star.size))
                    }
                }.cgImage
        }
        // Past the globe the sea fills the page and stays as it was.
        let scale = min(camera.scale, AtlasCamera.globeEnd)
        let extent = scale * page.magnification(at: scale) * 1.2
        globe.frame = CGRect(
            x: page.origin.x - extent, y: page.origin.y - extent, width: extent * 2, height: extent * 2)
        CATransaction.commit()
    }
}

/// The land, its coasts and the borders, between the sea and the native map.
final class AtlasBackdrop: UIView {
    var land: AtlasLand?
    var page = AtlasPage(bounds: .zero, isPad: false)
    var camera = AtlasCamera()
    var moving = false

    static let sky = UIColor(red: 5 / 255, green: 7 / 255, blue: 13 / 255, alpha: 1)
    private static let ground = gradient([0x26314F, 0x18213B])
    private static let coast = UIColor(red: 140 / 255, green: 170 / 255, blue: 1, alpha: 0.34).cgColor
    private static let borders = UIColor(red: 140 / 255, green: 170 / 255, blue: 1, alpha: 0.20).cgColor

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let origin = page.origin
        let magnification = page.magnification(at: camera.scale)
        let radius = camera.scale * magnification
        let globe = CGRect(x: origin.x - radius, y: origin.y - radius, width: radius * 2, height: radius * 2)
        let isGlobe = camera.scale <= AtlasCamera.globeEnd

        context.saveGState()
        if isGlobe {
            context.addEllipse(in: globe)
            context.clip()
        }
        if let land {
            let fills: CGPath
            let coasts: CGPath
            let borders: CGPath
            let borderAlpha = AtlasPage.smooth((camera.scale - 300) / 300)
            if camera.scale >= AtlasCamera.mapStart {
                let coast = flatPath(land.coast)
                fills = coast
                coasts = coast
                borders = flatPath(land.borders)
            } else {
                let coast = globePaths(land.coast, closed: true, radius: radius)
                fills = coast.fill
                coasts = coast.stroke
                borders =
                    borderAlpha > 0 ? globePaths(land.borders, closed: false, radius: radius).stroke : CGMutablePath()
            }
            context.saveGState()
            context.addPath(fills)
            context.clip(using: .evenOdd)
            let top = max(bounds.minY, globe.minY)
            let bottom = min(bounds.maxY, globe.maxY)
            context.drawLinearGradient(
                Self.ground, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            context.restoreGState()

            // Round joins on thousands of short segments cost more than everything else here.
            context.setLineJoin(moving ? .bevel : .round)
            context.setLineCap(moving ? .butt : .round)
            context.setLineWidth(min(1.4, max(0.6, radius / 320)))
            context.setStrokeColor(Self.coast)
            context.addPath(coasts)
            context.strokePath()
            if borderAlpha > 0 {
                context.setAlpha(borderAlpha)
                context.setStrokeColor(Self.borders)
                context.addPath(borders)
                context.strokePath()
            }
        }
        context.restoreGState()
    }

    private func flatPath(_ lines: [AtlasLand.Line]) -> CGPath {
        let path = CGMutablePath()
        let projection = camera.projection
        let width = projection.worldWidth
        let origin = page.origin
        let center = projection.mercatorCenterInWorld
        let viewport = page.mapRect(in: bounds.insetBy(dx: -2, dy: -2), camera: camera)
        for world in -1...1 {
            let shifted = viewport.offsetBy(dx: -Double(world), dy: 0)
            guard shifted.maxX >= 0, shifted.minX <= 1 else { continue }
            let transform = CGAffineTransform(
                a: width, b: 0, c: 0, d: width,
                tx: origin.x + (Double(world) - center.x) * width,
                ty: origin.y - center.y * width)
            for line in lines where line.flatBounds.intersects(shifted) {
                path.addPath(line.flat, transform: transform)
            }
        }
        return path
    }

    /// Cut each coastline at the horizon. A fill follows the limb between visible runs;
    /// only the real coastline receives a stroke.
    private func globePaths(_ lines: [AtlasLand.Line], closed: Bool, radius: Double) -> (fill: CGPath, stroke: CGPath) {
        let fill = CGMutablePath()
        let stroke = CGMutablePath()
        let projection = camera.projection
        let origin = page.origin
        let magnification = page.magnification(at: camera.scale)
        func screenPoint(_ vertex: AtlasLand.Vertex) -> CGPoint {
            let offset = projection.project(vertex.point, vector: vertex.vector).offset
            return CGPoint(x: origin.x + offset.x * magnification, y: origin.y + offset.y * magnification)
        }

        for line in lines {
            let vertices = moving && camera.scale < 1_000 ? line.coarse : line.vertices
            let hidden = closed ? vertices.firstIndex { projection.facing($0.vector) < 0 } : nil
            var previous = vertices[hidden ?? 0]
            var facing = projection.facing(previous.vector)
            var entry: CGPoint?
            var exit: CGPoint?
            if facing >= 0 {
                let point = screenPoint(previous)
                fill.move(to: point)
                stroke.move(to: point)
                entry = point
            }

            let start = hidden ?? 0
            let count = hidden == nil ? vertices.count - 1 : vertices.count
            for step in 1...count {
                let vertex = vertices[(start + step) % vertices.count]
                let nextFacing = projection.facing(vertex.vector)
                if (facing < 0) != (nextFacing < 0) {
                    let weight = facing / (facing - nextFacing)
                    let vector = simd_normalize(previous.vector + (vertex.vector - previous.vector) * weight)
                    let point = screenPoint(.init(point: AtlasProjection.coordinate(of: vector), vector: vector))
                    if nextFacing >= 0 {
                        stroke.move(to: point)
                        if let exit {
                            Self.connectLimb(fill, from: exit, to: point, origin: origin, radius: radius)
                        } else {
                            fill.move(to: point)
                            entry = point
                        }
                    } else {
                        stroke.addLine(to: point)
                        fill.addLine(to: point)
                        exit = point
                    }
                }
                if nextFacing >= 0 {
                    let point = screenPoint(vertex)
                    stroke.addLine(to: point)
                    fill.addLine(to: point)
                }
                previous = vertex
                facing = nextFacing
            }
            if closed, let entry {
                if let exit {
                    Self.connectLimb(fill, from: exit, to: entry, origin: origin, radius: radius)
                } else {
                    stroke.closeSubpath()
                }
                fill.closeSubpath()
            }
        }
        return (fill, stroke)
    }

    private static func connectLimb(_ path: CGMutablePath, from: CGPoint, to: CGPoint, origin: CGPoint, radius: CGFloat)
    {
        let start = atan2(from.y - origin.y, from.x - origin.x)
        let end = atan2(to.y - origin.y, to.x - origin.x)
        let delta = AtlasProjection.wrappedLongitude((end - start) * AtlasProjection.degrees) / AtlasProjection.degrees
        path.addArc(center: origin, radius: radius, startAngle: start, endAngle: start + delta, clockwise: delta < 0)
        path.addLine(to: to)
    }

    fileprivate static func gradient(_ hex: [Int], alphas: [CGFloat] = [1, 1]) -> CGGradient {
        let colors = zip(hex, alphas).map { value, alpha in
            UIColor(
                red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255,
                blue: Double(value & 255) / 255, alpha: alpha
            ).cgColor
        }
        return CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: nil)!
    }
}
