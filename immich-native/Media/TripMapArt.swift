import CryptoKit
import MapKit
import UIKit

/// The pop-up map's paper: a picture from Apple Maps with the water cut away, or printed
/// on a whole sheet when the trip was inland. Kept in memory, and on disk so Home doesn't wait for it.
actor TripMapArt {
    static let shared = TripMapArt()

    private nonisolated let made = MemoryImageCache(megabytes: 120)
    private var making: [TripBoard.WorldRect: Task<UIImage?, Never>] = [:]

    /// The paper for a board, the size of `TripBoard.size`; nil when Apple Maps can't be reached.
    func paper(for board: TripBoard) async -> UIImage? {
        let world = board.world
        if let image = ready(for: board) { return image }
        if let task = making[world] { return await task.value }
        let streets = board.widthKm < TripBoard.cityWidthKm
        let task = Task.detached(priority: .userInitiated) { () -> UIImage? in
            let file = Self.file(for: world)
            if let data = try? Data(contentsOf: file), let saved = UIImage(data: data, scale: 2) { return saved }
            guard let image = await Self.make(world, streets: streets) else { return nil }
            try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try? image.pngData()?.write(to: file, options: .atomic)
            return image
        }
        making[world] = task
        let image = await task.value
        making[world] = nil
        if let image {
            made.set(Self.key(world), image)
        }
        return image
    }

    /// The paper if it is in memory already.
    nonisolated func ready(for board: TripBoard) -> UIImage? { made.get(Self.key(board.world)) }

    private nonisolated static func key(_ world: TripBoard.WorldRect) -> String { "2|\(world.x)|\(world.y)|\(world.width)|\(world.height)" }

    private nonisolated static let folder = URL.cachesDirectory.appending(path: "trip-maps", directoryHint: .isDirectory)

    /// Named by a hash, so the file name doesn't tell where the trip went.
    private nonisolated static func file(for world: TripBoard.WorldRect) -> URL {
        let digest = SHA256.hash(data: Data(key(world).utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        return folder.appending(path: "\(digest).png")
    }

    /// Forgets every map, in memory and on disk.
    func clear() {
        made.removeAll()
        try? FileManager.default.removeItem(at: Self.folder)
    }

    private nonisolated struct Picture {
        let width, height: Int
        let rgba: [UInt8]
    }

    @concurrent nonisolated private static func make(_ world: TripBoard.WorldRect, streets: Bool) async -> UIImage? {
        guard let map = await picture(of: world, style: MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)) else { return nil }
        let mask = TripCutout.land(rgba: map.rgba, width: map.width, height: map.height)
        if TripCutout.isInland(mask, width: map.width, height: map.height),
           let relief = await picture(of: world, style: MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .default)) {
            let sheet = TripCutout.sheet(width: relief.width, height: relief.height)
            return image(TripCutout.paper(rgba: relief.rgba, mask: sheet, width: relief.width, height: relief.height, print: .colors), of: relief)
        }
        return image(TripCutout.paper(rgba: map.rgba, mask: mask, width: map.width, height: map.height, print: streets ? .streets : .nothing), of: map)
    }

    @concurrent nonisolated private static func picture(of world: TripBoard.WorldRect, style: MKStandardMapConfiguration) async -> Picture? {
        let full = MKMapSize.world
        let options = MKMapSnapshotter.Options()
        options.mapRect = MKMapRect(x: world.x * full.width, y: world.y * full.height, width: world.width * full.width, height: world.height * full.height)
        options.size = TripBoard.size
        style.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = style
        options.traitCollection = UITraitCollection { traits in
            traits.userInterfaceStyle = .light
            traits.displayScale = 2
        }
        guard let map = try? await MKMapSnapshotter(options: options).start().image.cgImage else { return nil }
        let width = map.width, height = map.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(map, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? Picture(width: width, height: height, rgba: pixels) : nil
    }

    private nonisolated static func image(_ paper: [UInt8], of map: Picture) -> UIImage? {
        guard let provider = CGDataProvider(data: Data(paper) as CFData),
              let image = CGImage(width: map.width, height: map.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: map.width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        return UIImage(cgImage: image, scale: CGFloat(map.width) / TripBoard.size.width, orientation: .up)
    }
}
