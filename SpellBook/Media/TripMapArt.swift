import CryptoKit
import MapKit
import UIKit

/// The papers of a pop-up map, all the size of `TripBoard.size`.
nonisolated struct TripPaper: Sendable {
    /// The sheet under the land; nil without a coast.
    var sea: UIImage?
    /// The land with the map printed on it; nil out at sea.
    var land: UIImage?
    /// Names on the water, level with the land.
    var names: UIImage?
}

/// Makes the pop-up map's papers from Apple Maps. Kept in memory, and on disk so Home doesn't wait for them.
actor TripMapArt {
    static let shared = TripMapArt()

    private nonisolated let made = PaperCache()
    private var making: [TripBoard.WorldRect: Task<TripPaper?, Never>] = [:]

    /// The papers for a board; nil when Apple Maps can't be reached.
    func paper(for board: TripBoard) async -> TripPaper? {
        let world = board.world
        if let paper = ready(for: board) { return paper }
        if let task = making[world] { return await task.value }
        let task = Task.detached(priority: .userInitiated) { () -> TripPaper? in
            let folder = Self.folder(for: world)
            if let saved = Self.load(folder) { return saved }
            guard var map = await Self.picture(of: world) else { return nil }
            if map.looksUnfinished, let again = await Self.picture(of: world) { map = again }
            let paper = Self.make(map)
            // A map with missing pieces is shown, but not kept for next time.
            if !map.looksUnfinished { Self.save(paper, to: folder) }
            return paper
        }
        making[world] = task
        let paper = await task.value
        making[world] = nil
        if let paper { made.set(Self.key(world), paper) }
        return paper
    }

    /// The papers if they are in memory already.
    nonisolated func ready(for board: TripBoard) -> TripPaper? { made.get(Self.key(board.world)) }

    /// Forgets every map, in memory and on disk.
    func clear() {
        made.removeAll()
        try? FileManager.default.removeItem(at: Self.root)
    }

    // MARK: Disk

    private nonisolated static func key(_ world: TripBoard.WorldRect) -> String {
        "\(world.width > widest ? 4 : 3)|\(world.x)|\(world.y)|\(world.width)|\(world.height)"
    }

    private nonisolated static let root: URL = {
        // Maps from before the sea had its own sheet.
        try? FileManager.default.removeItem(
            at: URL.cachesDirectory.appending(path: "trip-maps", directoryHint: .isDirectory))
        return URL.cachesDirectory.appending(path: "trip-papers", directoryHint: .isDirectory)
    }()

    /// Named by a hash, so the folder name doesn't tell where the trip went.
    private nonisolated static func folder(for world: TripBoard.WorldRect) -> URL {
        let digest = SHA256.hash(data: Data(key(world).utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        return root.appending(path: digest, directoryHint: .isDirectory)
    }

    private nonisolated static func load(_ folder: URL) -> TripPaper? {
        func image(_ name: String) -> UIImage? {
            (try? Data(contentsOf: folder.appending(path: name))).flatMap { UIImage(data: $0, scale: 2) }
        }
        let paper = TripPaper(sea: image("sea.png"), land: image("land.png"), names: image("names.png"))
        return paper.sea == nil && paper.land == nil ? nil : paper
    }

    /// Written beside its place and moved there, so a map is on disk whole or not at all.
    private nonisolated static func save(_ paper: TripPaper, to folder: URL) {
        let files = FileManager.default
        let draft = root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        do {
            try files.createDirectory(at: draft, withIntermediateDirectories: true)
            for (name, image) in [("sea.png", paper.sea), ("land.png", paper.land), ("names.png", paper.names)] {
                try image?.pngData()?.write(to: draft.appending(path: name))
            }
            try? files.removeItem(at: folder)
            try files.moveItem(at: draft, to: folder)
        } catch {
            try? files.removeItem(at: draft)
        }
    }

    // MARK: Making

    private nonisolated struct Picture: Sendable {
        let width, height: Int
        let rgba: [UInt8]
        let looksUnfinished: Bool
    }

    private nonisolated static func make(_ map: Picture) -> TripPaper {
        let width = map.width, height = map.height
        let mask = TripCutout.land(rgba: map.rgba, width: width, height: height)
        var paper = TripPaper()
        if mask.contains(1) {
            paper.land = image(TripCutout.landPaper(rgba: map.rgba, mask: mask, width: width, height: height), of: map)
        }
        if mask != TripCutout.sheet(width: width, height: height) {
            let water = TripCutout.seaPaper(rgba: map.rgba, mask: mask, width: width, height: height)
            paper.sea = image(water.sea, of: map)
            paper.names = image(water.names, of: map)
        }
        return paper
    }

    /// Apple Maps draws at most half the world in one picture, and quietly shows another part when asked for more.
    private nonisolated static let widest = 0.5

    private nonisolated static func picture(of world: TripBoard.WorldRect) async -> Picture? {
        guard let map = await world.width > widest ? wideMap(of: world) : snapshot(of: world, size: TripBoard.size)
        else { return nil }
        let width = map.width, height = map.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = context(bytes.baseAddress, width: width, height: height) else { return false }
            context.draw(map, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        return Picture(
            width: width, height: height, rgba: pixels,
            looksUnfinished: TripCutout.looksUnfinished(rgba: pixels, width: width, height: height))
    }

    /// A map wider than Apple Maps can draw at once, put together from three by three pictures.
    private nonisolated static func wideMap(of world: TripBoard.WorldRect) async -> CGImage? {
        let parts = 3
        // Each picture is drawn at the scale of the widest map there is, then made smaller.
        let zoom = world.width / widest
        let size = CGSize(
            width: TripBoard.size.width * zoom / Double(parts), height: TripBoard.size.height * zoom / Double(parts))
        let width = world.width / Double(parts), height = world.height / Double(parts)
        // The Apple Maps mark is at the bottom of every picture: some extra map there keeps it out.
        let extra = 24.0
        let taller = CGSize(width: size.width, height: size.height + extra)
        let pictures = await withTaskGroup(of: (Int, CGImage?).self) { group in
            for i in 0..<parts * parts {
                let x = world.x + Double(i % parts) * width, y = world.y + Double(i / parts) * height
                let part = TripBoard.WorldRect(x: x, y: y, width: width, height: height * taller.height / size.height)
                group.addTask { (i, await snapshot(of: part, size: taller)) }
            }
            return await group.reduce(into: [Int: CGImage]()) { $0[$1.0] = $1.1 }
        }
        let full = (width: Int(TripBoard.size.width * 2), height: Int(TripBoard.size.height * 2))
        guard pictures.count == parts * parts, let context = context(nil, width: full.width, height: full.height) else {
            return nil
        }
        context.interpolationQuality = .high
        let cell = CGSize(width: Double(full.width) / Double(parts), height: Double(full.height) / Double(parts))
        for i in 0..<parts * parts {
            guard let picture = pictures[i] else { return nil }
            // The extra map at the bottom lies under the picture below it, which is drawn later.
            let tall = cell.height * taller.height / size.height
            let top = Double(i / parts) * cell.height
            context.draw(
                picture,
                in: CGRect(
                    x: Double(i % parts) * cell.width, y: Double(full.height) - top - tall, width: cell.width,
                    height: tall))
        }
        return context.makeImage()
    }

    private nonisolated static func snapshot(of world: TripBoard.WorldRect, size: CGSize) async -> CGImage? {
        let full = MKMapSize.world
        let options = MKMapSnapshotter.Options()
        // A trip across the date line can start before the world's edge.
        let x = world.x - world.x.rounded(.down)
        options.mapRect = MKMapRect(
            x: x * full.width, y: world.y * full.height, width: world.width * full.width,
            height: world.height * full.height)
        options.size = size
        let style = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .default)
        style.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = style
        options.traitCollection = UITraitCollection { traits in
            traits.userInterfaceStyle = .light
            traits.displayScale = 2
        }
        return await Snapshot(options).image()?.cgImage
    }

    private nonisolated static func context(_ data: UnsafeMutableRawPointer?, width: Int, height: Int) -> CGContext? {
        CGContext(
            data: data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    private nonisolated static func image(_ paper: [UInt8], of map: Picture) -> UIImage? {
        guard let provider = CGDataProvider(data: Data(paper) as CFData),
            let image = CGImage(
                width: map.width, height: map.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: map.width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        return UIImage(cgImage: image, scale: CGFloat(map.width) / TripBoard.size.width, orientation: .up)
    }
}

/// One picture from Apple Maps, given up after a while so a stuck request doesn't hold up the maps behind it.
nonisolated private final class Snapshot: @unchecked Sendable {
    private static let limit = 12.0

    private let snapshotter: MKMapSnapshotter
    private let queue = DispatchQueue(label: "trip-map-snapshot")
    /// Only touched on `queue`.
    private var waiting: CheckedContinuation<UIImage?, Never>?

    init(_ options: MKMapSnapshotter.Options) { snapshotter = MKMapSnapshotter(options: options) }

    func image() async -> UIImage? {
        await withCheckedContinuation { continuation in
            queue.async {
                self.waiting = continuation
                self.snapshotter.start(with: self.queue) { snapshot, _ in self.finish(snapshot?.image) }
                self.queue.asyncAfter(deadline: .now() + Self.limit) {
                    guard self.waiting != nil else { return }
                    self.snapshotter.cancel()
                    self.finish(nil)
                }
            }
        }
    }

    private func finish(_ image: UIImage?) {
        waiting?.resume(returning: image)
        waiting = nil
    }
}

nonisolated private final class PaperCache: @unchecked Sendable {
    private final class Entry { let paper: TripPaper; init(_ paper: TripPaper) { self.paper = paper } }
    private let cache = NSCache<NSString, Entry>()

    init() { cache.totalCostLimit = 160 * 1024 * 1024 }

    func get(_ key: String) -> TripPaper? { cache.object(forKey: key as NSString)?.paper }

    func set(_ key: String, _ paper: TripPaper) {
        let sheets = [paper.sea, paper.land, paper.names].compactMap(\.self)
        let bytes = sheets.reduce(0) { $0 + Int($1.size.width * $1.scale * $1.size.height * $1.scale * 4) }
        cache.setObject(Entry(paper), forKey: key as NSString, cost: bytes)
    }

    func removeAll() { cache.removeAllObjects() }
}
