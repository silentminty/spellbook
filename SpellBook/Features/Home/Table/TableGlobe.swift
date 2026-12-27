import SwiftUI

/// Atlas as a globe on a brass stand: the dark earth with the library's lights. Awake, it turns slowly.
/// The earth is one flat picture slid sideways inside the circle. Drawn on a 190 × 220 sheet.
struct TableGlobe: View {
    let size: CGSize
    let wake: TableWake
    /// Home is on top, the app is active and nothing covers it.
    let onTop: Bool

    @Environment(Session.self) private var session
    @Environment(\.displayScale) private var displayScale
    @State private var earth: UIImage?
    @Environment(\.stationaryTable) private var stationary
    @State private var inViewport = false
    private var visible: Bool { stationary || inViewport }
    /// How long it has turned before, and since when it is turning now. It stops where it is.
    @State private var turned: TimeInterval = 0
    @State private var since: Date?

    /// The globe's diameter on the sheet; the map is as tall, and twice as wide for the whole way around.
    private static let diameter: CGFloat = 152
    private static let brass = Color(hex: 0xF0D28C)

    private var store: AtlasStore { session.atlas }
    /// The place the Bento tile's earth stands on, which the Atlas page opens at.
    private var rest: Double { store.tilePoint?.lon ?? 0 }

    private struct Picture: Equatable {
        let revision: Int
        let pixels: Int
    }

    var body: some View {
        let unit = min(size.width / 190, size.height / 220)
        let picture = Picture(
            revision: store.libraryRevision, pixels: Int((Self.diameter * unit * displayScale).rounded()))
        ZStack(alignment: .topLeading) {
            stand
            globe.onSheet(19, 16, Self.diameter, Self.diameter)
            meridian
        }
        .tableSheet(190, 220, in: size)
        .task(id: picture) {
            guard picture.pixels > 0 else { return }
            let lights = store.library.map(TableArt.globeLights) ?? []
            let drawn = await TableEarth.picture(lights: lights, height: picture.pixels, scale: displayScale * unit)
            if !Task.isCancelled, let drawn { earth = drawn }
        }
        .onChange(of: wake.moves, initial: true) {
            if wake.moves {
                since = .now
            } else if let started = since {
                turned += Date.now.timeIntervalSince(started)
                since = nil
            }
        }
        // As the Bento tile does, the globe moves on to a new place once per app opening.
        .onScrollVisibilityChange(threshold: 0.01) { inViewport = $0 }
        .onChange(of: visible && onTop && store.tileOpening != nil ? store.libraryRevision : nil, initial: true) {
            if visible, onTop, store.tileOpening != nil { store.turnTile() }
        }
        .onDisappear {
            inViewport = false
            store.cancelTileTurn()
        }
    }

    private var globe: some View {
        ZStack(alignment: .topLeading) {
            Color(hex: 0x0A1836)
            if wake.moves, let since {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                    map(seconds: turned + context.date.timeIntervalSince(since))
                }
                .transition(.identity)
            } else {
                map(seconds: turned).transition(.identity)
            }
            // Daylight from the upper left, and the dark limb.
            Circle().fill(
                RadialGradient(
                    stops: [
                        .init(color: Color(hex: 0xBFD8FF, opacity: 0.35), location: 0),
                        .init(color: .black.opacity(0), location: 0.5),
                        .init(color: .black.opacity(0.7), location: 1),
                    ],
                    center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0,
                    endRadius: Self.diameter * 0.8))
        }
        .frame(width: Self.diameter, height: Self.diameter, alignment: .topLeading)
        .clipShape(Circle())
    }

    @ViewBuilder private func map(seconds: Double) -> some View {
        if let earth {
            let longitude = TableArt.globeLongitude(rest: rest, seconds: seconds)
            Image(uiImage: earth)
                .resizable()
                .frame(width: Self.diameter * 3, height: Self.diameter)
                .offset(x: TableArt.globeOffset(longitude: longitude, worldWidth: Self.diameter * 2))
        }
    }

    private var stand: some View {
        ZStack(alignment: .topLeading) {
            TableSpotShadow(opacity: wake.isOpen ? 0.65 : 0.55).onSheet(30, 186, 130, 40)
            Ellipse().fill(Color(hex: 0x8A6430)).onSheet(45, 193, 100, 24)
            Ellipse().fill(Color(hex: 0xC99A4E)).onSheet(45, 189, 100, 24)
            Rectangle().fill(Color(hex: 0xB08340)).onSheet(90, 172, 10, 28)
        }
    }

    private var meridian: some View {
        ZStack(alignment: .topLeading) {
            Path { path in
                path.addArc(
                    center: CGPoint(x: 95, y: 92), radius: 86,
                    startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
            }
            .stroke(Color(hex: 0xE2BC72), lineWidth: 6)
            Circle().fill(Self.brass).onSheet(90, 3, 10, 10)
            Circle().fill(Self.brass).onSheet(90, 172, 10, 10)
        }
    }
}

/// The flat picture of the earth with the library's lights. It is made off the main actor and kept, so it is
/// only drawn again when the lights or its size change.
@MainActor private enum TableEarth {
    private struct Key: Equatable {
        let lights: [TableArt.Light]
        let height: Int
    }

    private static var last: (key: Key, image: UIImage)?

    /// `height` is in pixels; `scale` is pixels per point of the sheet.
    static func picture(lights: [TableArt.Light], height: Int, scale: CGFloat) async -> UIImage? {
        let key = Key(lights: lights, height: height)
        if let last, last.key == key { return last.image }
        guard let land = await AtlasLand.bundled.value, let glow = AtlasLightField.Sprites.glow else { return nil }
        let image = await draw(land: land, lights: lights, glow: glow, height: CGFloat(height), scale: scale)
        last = (key, image)
        return image
    }

    /// The map is one and a half turns wide, from 180° west, so that any stretch as wide as the globe is in it.
    @concurrent nonisolated private static func draw(
        land: AtlasLand, lights: [TableArt.Light], glow: CGImage, height: CGFloat, scale: CGFloat
    ) async -> UIImage {
        let world = height * 2
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: height * 3, height: height)
        func point(_ place: GeoPoint) -> CGPoint {
            CGPoint(x: (place.lon + 180) / 360 * world, y: (90 - place.lat) / 180 * height)
        }
        let coasts = CGMutablePath()
        for line in land.coast {
            // A coast that crosses 180° carries on past the map's edge instead of jumping back across it.
            // Near the poles the jump stays: it is how the land under the map is closed off.
            var shift = 0.0
            var previous: Double?
            coasts.addLines(
                between: line.coarse.map { vertex in
                    if let previous, abs(vertex.point.lon - previous) > 180, abs(vertex.point.lat) < 80 {
                        shift += vertex.point.lon < previous ? world : -world
                    }
                    previous = vertex.point.lon
                    let place = point(vertex.point)
                    return CGPoint(x: place.x + shift, y: place.y)
                })
            coasts.closeSubpath()
        }
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            context.setFillColor(UIColor(red: 13 / 255, green: 23 / 255, blue: 48 / 255, alpha: 1).cgColor)
            context.fill(CGRect(origin: .zero, size: size))
            for turn in [-world, 0, world] {
                context.saveGState()
                context.translateBy(x: turn, y: 0)
                context.addPath(coasts)
                context.setFillColor(UIColor(red: 44 / 255, green: 58 / 255, blue: 92 / 255, alpha: 1).cgColor)
                context.fillPath(using: .evenOdd)
                context.addPath(coasts)
                context.setStrokeColor(UIColor(red: 140 / 255, green: 170 / 255, blue: 1, alpha: 0.4).cgColor)
                context.setLineWidth(max(1, scale * 0.7))
                context.strokePath()
                context.restoreGState()
            }
            context.setBlendMode(.plusLighter)
            for light in lights {
                let diameter = (6 + 4 * log10(Double(light.count) + 1)) * scale
                let center = point(light.point)
                for turn in [-world, 0, world] {
                    let frame = CGRect(
                        x: center.x + turn - diameter / 2, y: center.y - diameter / 2,
                        width: diameter, height: diameter)
                    if frame.maxX > 0, frame.minX < size.width { context.draw(glow, in: frame) }
                }
            }
        }
    }
}
