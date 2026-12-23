import CoreGraphics
import Foundation

/// The pop-up map's geometry: where a trip's days and route fall on a flat board, and how the board
/// looks once it is turned and laid on its back.
nonisolated struct TripBoard: Hashable, Sendable {
    /// The board's own coordinates. Views scale it to the space they have.
    static let size = CGSize(width: 390, height: 300)
    /// How much the board is flattened to look like it lies on a table.
    static let squash: CGFloat = 0.6
    /// The least ground the board shows across, so a trip to one street still gets some map.
    static let minimumWidthKm = 2.5
    /// Boards narrower than this show a city: its streets are printed on the paper.
    static let cityWidthKm = 60.0
    private static let pinSpacing: CGFloat = 50

    /// A rectangle of the world in Web Mercator, where the whole world is 1 × 1 and y grows south.
    struct WorldRect: Hashable, Sendable {
        let x, y, width, height: Double
    }

    let world: WorldRect
    let widthKm: Double
    /// No place at all: there is no map to show, just paper.
    let isBlank: Bool
    /// One per day, moved apart so photos taken in the same spot don't hide each other.
    let pins: [CGPoint]
    let route: [CGPoint]

    init(points: [GeoPoint], route: [GeoPoint], minimumWidthKm: Double = Self.minimumWidthKm) {
        let origin = points.first?.lon ?? route.first?.lon ?? 0
        let unitPins = points.map { Self.mercator($0, near: origin) }
        let unitRoute = route.map { Self.mercator($0, near: origin) }
        let all = unitPins + unitRoute
        let xs = all.map(\.x), ys = all.map(\.y)
        let minX = xs.min() ?? 0.5, maxX = xs.max() ?? 0.5, minY = ys.min() ?? 0.5, maxY = ys.max() ?? 0.5
        let latitude = atan(sinh(.pi * (1 - (minY + maxY)))) // of the middle of the board
        let worldKm = 40_075 * max(0.05, cos(latitude))
        // The trip fills the middle of the board; the rest shows the land around it.
        let fill = 0.6
        let width = max((maxX - minX) / fill, (maxY - minY) / fill * Self.size.width / Self.size.height, minimumWidthKm / worldKm)
        let height = width * Self.size.height / Self.size.width
        let world = WorldRect(x: (minX + maxX - width) / 2, y: (minY + maxY - height) / 2, width: width, height: height)
        let place = { (p: CGPoint) in
            CGPoint(x: (p.x - world.x) / world.width * Self.size.width, y: (p.y - world.y) / world.height * Self.size.height)
        }
        self.world = world
        isBlank = all.isEmpty
        widthKm = width * worldKm
        pins = Self.spread(unitPins.map(place))
        // Within a city the way walked is a tangle: one line from day to day reads better.
        self.route = widthKm < Self.cityWidthKm ? pins : Self.simplified(unitRoute.map(place))
    }

    init(_ story: TripStory.Saved) {
        self.init(points: story.days.compactMap(\.point), route: story.route)
    }

    /// `near` keeps a trip across the date line in one piece.
    private static func mercator(_ p: GeoPoint, near origin: Double) -> CGPoint {
        var lon = p.lon
        if lon - origin > 180 { lon -= 360 } else if lon - origin < -180 { lon += 360 }
        let lat = min(85, max(-85, p.lat)) * .pi / 180
        return CGPoint(x: (lon + 180) / 360, y: (1 - asinh(tan(lat)) / .pi) / 2)
    }

    /// Pushes points that are too close apart, a little at a time, and keeps them on the board.
    static func spread(_ points: [CGPoint]) -> [CGPoint] {
        guard points.count > 1 else { return points }
        // Many days get less room each.
        let spacing = min(pinSpacing, 260 / CGFloat(points.count).squareRoot())
        let bounds = CGRect(origin: .zero, size: size).insetBy(dx: 40, dy: 36)
        var result = points
        for _ in 0..<60 {
            var moved = false
            for i in result.indices {
                for j in result.indices where j > i {
                    var dx = result[j].x - result[i].x, dy = result[j].y - result[i].y
                    var distance = hypot(dx, dy)
                    guard distance < spacing - 0.5 else { continue }
                    if distance < 0.01 {
                        // The same spot: pick a direction from the day so the result never changes.
                        let angle = Double(j) * 2.4
                        dx = cos(angle); dy = sin(angle); distance = 1
                    }
                    let push = (spacing - min(distance, spacing)) / 2 / distance
                    result[i].x -= dx * push; result[i].y -= dy * push
                    result[j].x += dx * push; result[j].y += dy * push
                    moved = true
                }
            }
            for i in result.indices {
                result[i].x = min(bounds.maxX, max(bounds.minX, result[i].x))
                result[i].y = min(bounds.maxY, max(bounds.minY, result[i].y))
            }
            if !moved { break }
        }
        return result
    }

    /// Drops points that barely move, so a day of walking around a square doesn't become a scribble.
    private static func simplified(_ points: [CGPoint]) -> [CGPoint] {
        var kept: [CGPoint] = []
        for point in points where kept.last.map({ hypot($0.x - point.x, $0.y - point.y) >= 9 }) ?? true { kept.append(point) }
        return Spells.thinned(kept, max: 80)
    }

    /// Where a board point shows once the board is turned by `degrees` and laid flat.
    static func project(_ p: CGPoint, degrees: Double) -> CGPoint {
        let a = degrees * .pi / 180
        let dx = p.x - size.width / 2, dy = p.y - size.height / 2
        return CGPoint(x: size.width / 2 + dx * cos(a) - dy * sin(a),
                       y: size.height / 2 + (dx * sin(a) + dy * cos(a)) * squash)
    }

    /// The days that stand on a small tile: those with the most photos, as long as they aren't crowded together.
    static func busiest(_ points: [CGPoint], counts: [Int], limit: Int, spacing: CGFloat = 80) -> [Int] {
        var picked: [Int] = []
        for i in counts.indices.sorted(by: { (counts[$0], $1) > (counts[$1], $0) }) where picked.count < limit {
            if picked.allSatisfy({ hypot(points[$0].x - points[i].x, points[$0].y - points[i].y) >= spacing }) { picked.append(i) }
        }
        return picked.sorted()
    }
}

/// Cuts the land out of a picture of a map, so it can be drawn as a piece of paper.
nonisolated enum TripCutout {
    /// Which pixels are paper: the land, inside a rounded sheet. `rgba` is a light Apple map, 4 bytes a pixel.
    static func land(rgba: [UInt8], width: Int, height: Int) -> [UInt8] {
        let count = width * height
        guard count > 0, rgba.count >= count * 4 else { return [] }
        var mask = [UInt8](repeating: 0, count: count)
        // Water is the only thing on the light map that is clearly more blue than red.
        for i in 0..<count where Int(rgba[i * 4 + 2]) - Int(rgba[i * 4]) < 26 { mask[i] = 1 }
        // Ferry lines and names on the water are thin: shrinking and growing the land wipes them out.
        mask = box(box(mask, width: width, height: height, radius: 3, all: true), width: width, height: height, radius: 3, all: false)
        removeSpecks(&mask, width: width, height: height, land: 1, smallerThan: count / 900)
        // Road signs and ponds on land are small patches of blue.
        removeSpecks(&mask, width: width, height: height, land: 0, smallerThan: count / 400)
        // Rivers are long but thin. Cut out, they look like cracks: growing and shrinking the land closes them.
        let river = max(2, width / 260)
        mask = box(box(mask, width: width, height: height, radius: river, all: false), width: width, height: height, radius: river, all: true)
        // What is left of a river that is wide in places.
        removeSpecks(&mask, width: width, height: height, land: 0, smallerThan: count / 400)

        var inside = 0, sheet = 0
        for y in 0..<height {
            for x in 0..<width {
                let isSheet = onSheet(x: x, y: y, width: width, height: height)
                if isSheet { sheet += 1; inside += Int(mask[y * width + x]) } else { mask[y * width + x] = 0 }
            }
        }
        // Out at sea there is nothing to cut out: show the whole sheet.
        if inside * 100 < sheet {
            for y in 0..<height { for x in 0..<width where onSheet(x: x, y: y, width: width, height: height) { mask[y * width + x] = 1 } }
        }
        return mask
    }

    /// True when hardly any water was cut out: without a coast the paper has no shape of its own, so the map is printed on it.
    static func isInland(_ mask: [UInt8], width: Int, height: Int) -> Bool {
        var land = 0, sheet = 0
        for y in 0..<height {
            for x in 0..<width where onSheet(x: x, y: y, width: width, height: height) {
                sheet += 1
                land += Int(mask[y * width + x])
            }
        }
        return land * 100 >= sheet * 90
    }

    /// The whole sheet, water and all.
    static func sheet(width: Int, height: Int) -> [UInt8] {
        var mask = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height { for x in 0..<width where onSheet(x: x, y: y, width: width, height: height) { mask[y * width + x] = 1 } }
        return mask
    }

    private static func onSheet(x: Int, y: Int, width: Int, height: Int) -> Bool {
        let u = abs((Double(x) + 0.5) / Double(width) * 2 - 1) / 0.97, v = abs((Double(y) + 0.5) / Double(height) * 2 - 1) / 0.97
        return u * u * u + v * v * v <= 1
    }

    /// For each pixel, whether all (or any) of the square around it is set. The outside counts as the nearest edge.
    private static func box(_ mask: [UInt8], width: Int, height: Int, radius: Int, all: Bool) -> [UInt8] {
        let need = all ? 2 * radius + 1 : 1
        func pass(_ source: [UInt8], lines: Int, length: Int, line: Int, step: Int) -> [UInt8] {
            var out = source
            source.withUnsafeBufferPointer { source in
                out.withUnsafeMutableBufferPointer { out in
                    for l in 0..<lines {
                        let base = l * line
                        var sum = 0
                        for i in -radius...radius { sum += Int(source[base + min(length - 1, max(0, i)) * step]) }
                        var i = 0
                        while i < length {
                            out[base + i * step] = sum >= need ? 1 : 0
                            let entering = i + radius + 1 < length ? i + radius + 1 : length - 1
                            let leaving = i > radius ? i - radius : 0
                            sum += Int(source[base + entering * step]) - Int(source[base + leaving * step])
                            i += 1
                        }
                    }
                }
            }
            return out
        }
        return pass(pass(mask, lines: height, length: width, line: width, step: 1), lines: width, length: height, line: 1, step: width)
    }

    /// Flips connected patches of `land` that are smaller than `limit` pixels.
    private static func removeSpecks(_ mask: inout [UInt8], width: Int, height: Int, land: UInt8, smallerThan limit: Int) {
        var seen = [Bool](repeating: false, count: mask.count)
        var patch: [Int] = []
        for start in mask.indices where mask[start] == land && !seen[start] {
            patch.removeAll(keepingCapacity: true)
            patch.append(start)
            seen[start] = true
            var next = 0
            while next < patch.count {
                let i = patch[next], x = i % width
                next += 1
                if x > 0, mask[i - 1] == land, !seen[i - 1] { seen[i - 1] = true; patch.append(i - 1) }
                if x < width - 1, mask[i + 1] == land, !seen[i + 1] { seen[i + 1] = true; patch.append(i + 1) }
                if i >= width, mask[i - width] == land, !seen[i - width] { seen[i - width] = true; patch.append(i - width) }
                if i + width < mask.count, mask[i + width] == land, !seen[i + width] { seen[i + width] = true; patch.append(i + width) }
            }
            if patch.count < limit { for i in patch { mask[i] = 1 - land } }
        }
    }

    /// What the map leaves on the paper.
    enum Print {
        case nothing
        /// Roads and names, faintly, for a trip within a city.
        case streets
        /// The map in soft ink colors: mountains, rivers, roads and names.
        case colors
    }

    /// The paper as premultiplied RGBA.
    static func paper(rgba: [UInt8], mask: [UInt8], width: Int, height: Int, print: Print) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: width * height * 4)
        // Plain loops over raw memory keep this quick in unoptimized builds too.
        rgba.withUnsafeBufferPointer { rgba in
            mask.withUnsafeBufferPointer { mask in
                out.withUnsafeMutableBufferPointer { out in
                    var y = 1
                    while y < height - 1 {
                        var x = 1
                        while x < width - 1 {
                            let m = y * width + x
                            x += 1
                            // Averaging the neighbors gives the cut a smooth edge.
                            let above = mask[m - width - 1] &+ mask[m - width] &+ mask[m - width + 1]
                            let beside = mask[m - 1] &+ mask[m] &+ mask[m + 1]
                            let below = mask[m + width - 1] &+ mask[m + width] &+ mask[m + width + 1]
                            let sum = Int(above &+ beside &+ below)
                            if sum == 0 { continue }
                            let i = m * 4
                            // 0...256 for each color, from the darkest ink to blank paper.
                            var red = 256, green = 256, blue = 256
                            switch print {
                            case .nothing: break
                            case .streets:
                                let light = Int(rgba[i]) + Int(rgba[i + 1]) + Int(rgba[i + 2])
                                red = 210 + min(46, max(0, (light - 551) / 4))
                                green = red
                                blue = red
                            case .colors:
                                // Halfway to gray, so the inks sit on the paper instead of glowing.
                                let r = Int(rgba[i]), g = Int(rgba[i + 1]), b = Int(rgba[i + 2])
                                let gray = (r + g + b) / 3
                                red = (r + gray) / 2 + 1
                                green = (g + gray) / 2 + 1
                                blue = (b + gray) / 2 + 1
                            }
                            out[i] = UInt8(0xEC * red * sum / 2304)
                            out[i + 1] = UInt8(0xE0 * green * sum / 2304)
                            out[i + 2] = UInt8(0xC6 * blue * sum / 2304)
                            out[i + 3] = UInt8(255 * sum / 9)
                        }
                        y += 1
                    }
                }
            }
        }
        return out
    }
}
