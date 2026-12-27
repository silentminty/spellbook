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
    /// Boards narrower than this show a city: the route goes from day to day.
    static let cityWidthKm = 60.0
    private static let pinSpacing: CGFloat = 50
    /// Room below a map near the South Pole, which `TripMapArt` needs for the lowest pictures of a wide map.
    static let poleMargin = 0.032

    /// A rectangle of the world in Web Mercator, where the whole world is 1 × 1 and y grows south.
    struct WorldRect: Hashable, Sendable {
        let x, y, width, height: Double

        /// Where a map of `old` belongs on a board showing this place. Nil when they have too little in common.
        func slip(from old: WorldRect) -> CGAffineTransform? {
            if old == self { return .identity }
            let scale = old.width / width
            let dx = (old.x - x) / width, dy = (old.y - y) / height
            guard (0.7...1.45).contains(scale), abs(dx + (scale - 1) / 2) < 0.25, abs(dy + (scale - 1) / 2) < 0.25
            else { return nil }
            return CGAffineTransform(
                a: scale, b: 0, c: 0, d: scale, tx: dx * TripBoard.size.width, ty: dy * TripBoard.size.height)
        }
    }

    let world: WorldRect
    let widthKm: Double
    /// No place at all: there is no map to show, just paper.
    let isBlank: Bool
    /// One per day, moved apart so photos taken in the same spot don't hide each other.
    let pins: [CGPoint]
    /// The stops the route line goes through.
    let route: [CGPoint]
    /// The day of each stop on the route.
    let routeDays: [Int]

    /// `pointDays` and `routeDays` are the day keys of the points; without them everything is one day.
    init(
        points: [GeoPoint], route: [GeoPoint], pointDays: [Int] = [], routeDays: [Int] = [],
        minimumWidthKm: Double = Self.minimumWidthKm
    ) {
        let origin = points.first?.lon ?? route.first?.lon ?? 0
        let unitPins = points.map { Self.mercator($0, near: origin) }
        let unitRoute = route.map { Self.mercator($0, near: origin) }
        let all = unitPins + unitRoute
        let xs = all.map(\.x), ys = all.map(\.y)
        let minX = xs.min() ?? 0.5, maxX = xs.max() ?? 0.5, minY = ys.min() ?? 0.5, maxY = ys.max() ?? 0.5
        let latitude = atan(sinh(.pi * (1 - (minY + maxY))))  // of the middle of the board
        let worldKm = 40_075 * max(0.05, cos(latitude))
        // The trip fills the middle of the board; the rest shows the land around it.
        let fill = 0.6
        let least = max(
            (maxX - minX) / fill, (maxY - minY) / fill * Self.size.width / Self.size.height, minimumWidthKm / worldKm)
        // Rounded, so a photo more or less usually keeps the same map instead of asking for a new one.
        // Never wider than the world.
        let width = min(1, pow(2, (log2(least) * 4).rounded(.up) / 4))
        let height = width * Self.size.height / Self.size.width
        let grid = width / 16
        // There is no map past the poles.
        let top = min(
            max(0, 1 - height - Self.poleMargin), max(0, ((minY + maxY - height) / 2 / grid).rounded() * grid))
        let world = WorldRect(
            x: ((minX + maxX - width) / 2 / grid).rounded() * grid, y: top,
            width: width, height: height)
        let place = { (p: CGPoint) in
            CGPoint(
                x: (p.x - world.x) / world.width * Self.size.width, y: (p.y - world.y) / world.height * Self.size.height
            )
        }
        self.world = world
        isBlank = all.isEmpty
        widthKm = width * worldKm
        pins = Self.spread(unitPins.map(place))
        // Within a city the way walked is a tangle: one line from day to day reads better.
        let pointDays = pointDays.count == points.count ? pointDays : Array(repeating: 0, count: points.count)
        let days = routeDays.count == route.count ? routeDays : Array(repeating: 0, count: route.count)
        if widthKm < Self.cityWidthKm {
            self.route = pins
            self.routeDays = pointDays
        } else {
            var photos: [Int: CGPoint] = [:]
            for (i, point) in points.enumerated() {
                if let at = route.indices.first(where: {
                    route[$0] == point && days[$0] == pointDays[i] && photos[$0] == nil
                }) {
                    photos[at] = pins[i]
                }
            }
            let stops = Self.stops(unitRoute.map(place), days: days, photos: photos)
            self.route = stops.map(\.point)
            self.routeDays = stops.map(\.day)
        }
    }

    init(_ story: TripStory.Saved) {
        let days = story.days.filter { $0.point != nil }
        self.init(
            points: days.compactMap(\.point), route: story.route, pointDays: days.map(\.dayKey),
            routeDays: story.routeDays)
    }

    /// Where a point of the ground is on this board, in its own coordinates.
    func point(of place: GeoPoint) -> CGPoint {
        let unit = Self.mercator(place, near: (world.x + world.width / 2) * 360 - 180)
        // The board may sit a whole world over from where the point is counted.
        let x = unit.x + (world.x + world.width / 2 - unit.x).rounded()
        return CGPoint(
            x: (x - world.x) / world.width * Self.size.width,
            y: (unit.y - world.y) / world.height * Self.size.height)
    }

    /// The place in the middle of the board.
    var middle: GeoPoint {
        let x = world.x + world.width / 2, y = world.y + world.height / 2
        return GeoPoint(
            lat: atan(sinh(.pi * (1 - 2 * y))) * 180 / .pi, lon: AtlasProjection.wrappedLongitude(x * 360 - 180))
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

    /// A place the route goes through.
    struct Stop: Hashable, Sendable {
        /// Where the line goes: the standing photo, if there is one here.
        var point: CGPoint
        let day: Int
        /// Where it was on the map, before photos were moved apart.
        let spot: CGPoint
        let hasPhoto: Bool
    }

    /// The way through the photos as a few clear stops. Every standing photo is one of them; walking around in one
    /// place is a single stop, and a short way out and back is left out.
    static func stops(_ route: [CGPoint], days: [Int], photos: [Int: CGPoint]) -> [Stop] {
        var reach: CGFloat = 14
        var result = stops(route, days: days, photos: photos, reach: reach)
        // A long trip with stops all over gets a coarser line.
        while result.count > max(60, photos.count), reach < 50 {
            reach *= 1.4
            result = stops(route, days: days, photos: photos, reach: reach)
        }
        return result
    }

    /// `photos` has the route points that carry a standing photo, and where it stands.
    private static func stops(_ route: [CGPoint], days: [Int], photos: [Int: CGPoint], reach: CGFloat) -> [Stop] {
        func apart(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
        let standing = photos.map { (spot: route[$0.key], day: days[$0.key], at: $0.value, index: $0.key) }.sorted {
            $0.index < $1.index
        }
        var stops: [Stop] = []
        for i in route.indices {
            let spot = route[i], day = days[i]
            if let photo = photos[i] {
                // The steps just before it were already there.
                while let last = stops.last, !last.hasPhoto, last.day == day, apart(last.spot, spot) < reach {
                    stops.removeLast()
                }
                stops.append(Stop(point: photo, day: day, spot: spot, hasPhoto: true))
                continue
            }
            if let last = stops.last, last.day == day, apart(last.spot, spot) < reach { continue }
            // Back at a photo's place, the line comes back to the photo.
            let near = standing.filter { apart($0.spot, spot) < reach }
            let home = near.first { $0.day == day } ?? near.first
            stops.append(Stop(point: home?.at ?? spot, day: day, spot: spot, hasPhoto: false))
        }
        var i = 1
        while i + 1 < stops.count {
            let before = stops[i - 1], here = stops[i], after = stops[i + 1]
            let isDetour =
                !here.hasPhoto && before.day == here.day && here.day == after.day
                && apart(before.spot, after.spot) < reach && apart(before.spot, here.spot) < reach * 2.2
                && !(before.hasPhoto && after.hasPhoto)
            guard isDetour else { i += 1; continue }
            stops.remove(at: i)
            // The two ends are the same place: one of them is enough.
            stops.remove(at: after.hasPhoto ? i - 1 : i)
            i = max(1, i - 1)
        }
        // Two visits in a row to one spot are one.
        return stops.reduce(into: []) { kept, stop in
            if kept.last?.point != stop.point || kept.last?.day != stop.day { kept.append(stop) }
        }
    }

    /// Where a board point shows once the board is turned by `degrees` and laid flat.
    static func project(_ p: CGPoint, degrees: Double) -> CGPoint {
        let a = degrees * .pi / 180
        let dx = p.x - size.width / 2, dy = p.y - size.height / 2
        return CGPoint(
            x: size.width / 2 + dx * cos(a) - dy * sin(a),
            y: size.height / 2 + (dx * sin(a) + dy * cos(a)) * squash)
    }

    /// The days that stand on a small tile: those with the most photos, as long as they aren't crowded together.
    static func busiest(_ points: [CGPoint], counts: [Int], limit: Int, spacing: CGFloat = 80) -> [Int] {
        var picked: [Int] = []
        for i in counts.indices.sorted(by: { (counts[$0], $1) > (counts[$1], $0) }) where picked.count < limit {
            if picked.allSatisfy({ hypot(points[$0].x - points[i].x, points[$0].y - points[i].y) >= spacing }) {
                picked.append(i)
            }
        }
        return picked.sorted()
    }
}

/// Takes a picture of a map apart into the pop-up map's papers: the land, the sea it lies on, and the names on the sea.
/// Pictures are light Apple maps, 4 bytes a pixel; papers are premultiplied RGBA.
nonisolated enum TripCutout {
    /// With less water than this there is no coast to show: the land is the whole sheet.
    private static let leastWater = 0.03

    /// Which pixels are land, inside a rounded sheet. Rivers and ponds count as land: they are printed on it.
    static func land(rgba: [UInt8], width: Int, height: Int) -> [UInt8] {
        let count = width * height
        guard count > 0, rgba.count >= count * 4 else { return [] }
        var mask = [UInt8](repeating: 0, count: count)
        // Water is the only thing on the light map that is clearly more blue than red. Dark pixels are names.
        for i in 0..<count {
            let r = Int(rgba[i * 4]), g = Int(rgba[i * 4 + 1]), b = Int(rgba[i * 4 + 2])
            if b - r < 26, r + g + b > 400 { mask[i] = 1 }
        }
        // Ferry lines and the edges of names are thin: shrinking and growing the land wipes them out.
        mask = box(
            box(mask, width: width, height: height, radius: 1, all: true), width: width, height: height, radius: 1,
            all: false)
        removeSpecks(&mask, width: width, height: height, land: 1, smallerThan: count / 4000)
        // Names, road signs and ponds on land are small holes.
        removeSpecks(&mask, width: width, height: height, land: 0, smallerThan: count / 400)
        // Rivers are long but thin. Cut out, they look like cracks: growing and shrinking the land closes them.
        let river = max(2, width / 260)
        mask = box(
            box(mask, width: width, height: height, radius: river, all: false), width: width, height: height,
            radius: river, all: true)
        // What is left of a river that is wide in places.
        removeSpecks(&mask, width: width, height: height, land: 0, smallerThan: count / 400)

        let sheet = sheet(width: width, height: height)
        var inside = 0, whole = 0
        for i in 0..<count {
            mask[i] &= sheet[i]
            inside += Int(mask[i])
            whole += Int(sheet[i])
        }
        return Double(whole - inside) < Double(whole) * leastWater ? sheet : mask
    }

    /// The whole sheet, water and all.
    static func sheet(width: Int, height: Int) -> [UInt8] {
        var mask = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width where onSheet(x: x, y: y, width: width, height: height) { mask[y * width + x] = 1 }
        }
        return mask
    }

    private static func onSheet(x: Int, y: Int, width: Int, height: Int) -> Bool {
        let u = abs((Double(x) + 0.5) / Double(width) * 2 - 1) / 0.97,
            v = abs((Double(y) + 0.5) / Double(height) * 2 - 1) / 0.97
        return u * u * u + v * v * v <= 1
    }

    /// True when much of the picture is one flat color that isn't water, like a map whose tiles didn't arrive.
    static func looksUnfinished(rgba: [UInt8], width: Int, height: Int) -> Bool {
        let columns = 12, rows = 9
        guard width >= columns, height >= rows, rgba.count >= width * height * 4 else { return true }
        var flat = 0
        for row in 0..<rows {
            for column in 0..<columns {
                let x0 = column * width / columns, y0 = row * height / rows
                let first = (y0 * width + x0) * 4
                let r = Int(rgba[first]), g = Int(rgba[first + 1]), b = Int(rgba[first + 2])
                if b - r >= 26 { continue }
                var same = true
                var y = y0
                while same, y < (row + 1) * height / rows {
                    var x = x0
                    while x < (column + 1) * width / columns {
                        let i = (y * width + x) * 4
                        if abs(Int(rgba[i]) - r) + abs(Int(rgba[i + 1]) - g) + abs(Int(rgba[i + 2]) - b) > 4 {
                            same = false; break
                        }
                        x += 2
                    }
                    y += 2
                }
                if same { flat += 1 }
            }
        }
        return flat * 4 > columns * rows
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
        return pass(
            pass(mask, lines: height, length: width, line: width, step: 1), lines: width, length: height, line: 1,
            step: width)
    }

    /// Flips connected patches of `land` that are smaller than `limit` pixels.
    private static func removeSpecks(
        _ mask: inout [UInt8], width: Int, height: Int, land: UInt8, smallerThan limit: Int
    ) {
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
                if i >= width, mask[i - width] == land, !seen[i - width] {
                    seen[i - width] = true; patch.append(i - width)
                }
                if i + width < mask.count, mask[i + width] == land, !seen[i + width] {
                    seen[i + width] = true; patch.append(i + width)
                }
            }
            if patch.count < limit { for i in patch { mask[i] = 1 - land } }
        }
    }

    // MARK: Papers

    /// The land with the map printed on it in soft ink colors: mountains, rivers, roads and names.
    static func landPaper(rgba: [UInt8], mask: [UInt8], width: Int, height: Int) -> [UInt8] {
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
                            let sum = coverage(mask, at: m, width: width)
                            if sum == 0 { continue }
                            let i = m * 4
                            print(
                                Int(rgba[i]), Int(rgba[i + 1]), Int(rgba[i + 2]), alpha: 255 * sum / 9, to: out, at: i)
                        }
                        y += 1
                    }
                }
            }
        }
        return out
    }

    /// The sea sheet under the land, in the map's own shades of water without lines or names, and those names on their
    /// own, to lie level with the land so a name across the coast stays in one piece.
    static func seaPaper(rgba: [UInt8], mask: [UInt8], width: Int, height: Int) -> (sea: [UInt8], names: [UInt8]) {
        let sheet = sheet(width: width, height: height)
        let shades = waterShades(rgba: rgba, width: width, height: height)
        var sea = [UInt8](repeating: 0, count: width * height * 4), names = sea
        rgba.withUnsafeBufferPointer { rgba in
            mask.withUnsafeBufferPointer { mask in
                sheet.withUnsafeBufferPointer { sheet in
                    shades.colors.withUnsafeBufferPointer { shade in
                        sea.withUnsafeMutableBufferPointer { sea in
                            names.withUnsafeMutableBufferPointer { names in
                                var y = 1
                                while y < height - 1 {
                                    // Between the centers of four blocks.
                                    let v = max(0, min(Float(shades.rows - 1), (Float(y) + 0.5) / Float(block) - 0.5))
                                    let row = min(shades.rows - 1, Int(v)), below = min(shades.rows - 1, row + 1),
                                        fy = v - Float(row)
                                    var x = 1
                                    while x < width - 1 {
                                        let m = y * width + x
                                        let u = max(
                                            0, min(Float(shades.columns - 1), (Float(x) + 0.5) / Float(block) - 0.5))
                                        x += 1
                                        let sum = coverage(sheet, at: m, width: width)
                                        if sum == 0 { continue }
                                        let column = min(shades.columns - 1, Int(u)),
                                            right = min(shades.columns - 1, column + 1), fx = u - Float(column)
                                        let a = (row * shades.columns + column) * 3,
                                            b = (row * shades.columns + right) * 3
                                        let c = (below * shades.columns + column) * 3,
                                            d = (below * shades.columns + right) * 3
                                        let wa = (1 - fx) * (1 - fy), wb = fx * (1 - fy), wc = (1 - fx) * fy,
                                            wd = fx * fy
                                        let red = Int(shade[a] * wa + shade[b] * wb + shade[c] * wc + shade[d] * wd)
                                        let green = Int(
                                            shade[a + 1] * wa + shade[b + 1] * wb + shade[c + 1] * wc + shade[d + 1]
                                                * wd)
                                        let blue = Int(
                                            shade[a + 2] * wa + shade[b + 2] * wb + shade[c + 2] * wc + shade[d + 2]
                                                * wd)
                                        let i = m * 4
                                        print(red, green, blue, alpha: 255 * sum / 9, to: sea, at: i)
                                        guard mask[m] == 0, sheet[m] == 1 else { continue }
                                        let r = Int(rgba[i]), g = Int(rgba[i + 1]), bl = Int(rgba[i + 2])
                                        let darker = red + green + blue - r - g - bl
                                        if darker > 60 {
                                            print(r, g, bl, alpha: min(255, (darker - 60) * 2), to: names, at: i)
                                        }
                                    }
                                    y += 1
                                }
                            }
                        }
                    }
                }
            }
        }
        return (sea, names)
    }

    /// How many of the nine pixels around one are set: averaging them gives the cut a smooth edge.
    @inline(__always)
    private static func coverage(_ mask: UnsafeBufferPointer<UInt8>, at m: Int, width: Int) -> Int {
        let above = mask[m - width - 1] &+ mask[m - width] &+ mask[m - width + 1]
        let beside = mask[m - 1] &+ mask[m] &+ mask[m + 1]
        let below = mask[m + width - 1] &+ mask[m + width] &+ mask[m + width + 1]
        return Int(above &+ beside &+ below)
    }

    /// Halfway to gray and on cream paper, so the inks sit on the sheet instead of glowing.
    @inline(__always)
    private static func print(
        _ r: Int, _ g: Int, _ b: Int, alpha: Int, to out: UnsafeMutableBufferPointer<UInt8>, at i: Int
    ) {
        let gray = (r + g + b) / 3
        out[i] = UInt8(0xEC * ((r + gray) / 2 + 1) * alpha / 65_280)
        out[i + 1] = UInt8(0xE0 * ((g + gray) / 2 + 1) * alpha / 65_280)
        out[i + 2] = UInt8(0xC6 * ((b + gray) / 2 + 1) * alpha / 65_280)
        out[i + 3] = UInt8(alpha)
    }

    private static let block = 4

    /// The water's color around each block of pixels, from water pixels only, spread under the land.
    private static func waterShades(rgba: [UInt8], width: Int, height: Int) -> (
        colors: [Float], columns: Int, rows: Int
    ) {
        let columns = max(1, width / block), rows = max(1, height / block)
        let rough = waterAverages(rgba: rgba, width: width, height: height, columns: columns, rows: rows, near: nil)
        // Again without the names and lines on the water, which are darker than what is around them.
        return (
            waterAverages(rgba: rgba, width: width, height: height, columns: columns, rows: rows, near: rough), columns,
            rows
        )
    }

    private static func waterAverages(rgba: [UInt8], width: Int, height: Int, columns: Int, rows: Int, near: [Float]?)
        -> [Float]
    {
        // Red, green, blue and how many pixels, for each block.
        var sums = [Float](repeating: 0, count: columns * rows * 4)
        var total: [Float] = [0, 0, 0, 0]
        for y in 0..<min(height, rows * block) {
            for x in 0..<min(width, columns * block) {
                let i = (y * width + x) * 4, at = y / block * columns + x / block
                let r = Int(rgba[i]), g = Int(rgba[i + 1]), b = Int(rgba[i + 2])
                guard b - r >= 26, r + g + b > 400 else { continue }
                if let near, Float(r + g + b) < near[at * 3] + near[at * 3 + 1] + near[at * 3 + 2] - 6 { continue }
                let s = at * 4
                sums[s] += Float(r); sums[s + 1] += Float(g); sums[s + 2] += Float(b); sums[s + 3] += 1
                total[0] += Float(r); total[1] += Float(g); total[2] += Float(b); total[3] += 1
            }
        }
        let average: [Float] =
            total[3] > 0 ? [total[0] / total[3], total[1] / total[3], total[2] / total[3]] : [190, 225, 245]
        for _ in 0..<2 {
            sums = blurred(sums, lines: rows, length: columns, line: columns, step: 1)
            sums = blurred(sums, lines: columns, length: rows, line: 1, step: columns)
        }
        var colors = [Float](repeating: 0, count: columns * rows * 3)
        for i in 0..<columns * rows {
            let n = sums[i * 4 + 3]
            for c in 0..<3 { colors[i * 3 + c] = n > 0.01 ? sums[i * 4 + c] / n : average[c] }
        }
        return colors
    }

    /// A running average along each line.
    private static func blurred(_ source: [Float], lines: Int, length: Int, line: Int, step: Int) -> [Float] {
        let radius = 3
        var out = source
        for l in 0..<lines {
            for i in 0..<length {
                let to = (l * line + i * step) * 4
                for c in 0..<4 {
                    var sum: Float = 0
                    for j in max(0, i - radius)...min(length - 1, i + radius) {
                        sum += source[(l * line + j * step) * 4 + c]
                    }
                    out[to + c] = sum / Float(2 * radius + 1)
                }
            }
        }
        return out
    }
}
