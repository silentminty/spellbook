import CryptoKit
import MapKit
import UIKit

/// The pop-up map's paper: a picture from Apple Maps with the water cut away. Kept in memory, and on disk so Home doesn't wait for it.
actor TripMapArt {
    static let shared = TripMapArt()

    private var made: [TripBoard.WorldRect: UIImage] = [:]
    private var making: [TripBoard.WorldRect: Task<UIImage?, Never>] = [:]

    /// The paper for a board, the size of `TripBoard.size`; nil when Apple Maps can't be reached.
    func paper(for board: TripBoard) async -> UIImage? {
        let world = board.world
        if let image = made[world] { return image }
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
            if made.count >= 24 { made.removeAll() }
            made[world] = image
        }
        return image
    }

    private nonisolated static let folder = URL.cachesDirectory.appending(path: "trip-maps", directoryHint: .isDirectory)

    /// Named by a hash, so the file name doesn't tell where the trip went.
    private nonisolated static func file(for world: TripBoard.WorldRect) -> URL {
        let key = "1|\(world.x)|\(world.y)|\(world.width)|\(world.height)"
        let digest = SHA256.hash(data: Data(key.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        return folder.appending(path: "\(digest).png")
    }

    /// Forgets every map, in memory and on disk.
    func clear() {
        made = [:]
        try? FileManager.default.removeItem(at: Self.folder)
    }

    @concurrent nonisolated private static func make(_ world: TripBoard.WorldRect, streets: Bool) async -> UIImage? {
        let full = MKMapSize.world
        let options = MKMapSnapshotter.Options()
        options.mapRect = MKMapRect(x: world.x * full.width, y: world.y * full.height, width: world.width * full.width, height: world.height * full.height)
        options.size = TripBoard.size
        let style = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        style.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = style
        options.traitCollection = UITraitCollection { traits in
            traits.userInterfaceStyle = .light
            traits.displayScale = 2
        }
        guard let map = try? await MKMapSnapshotter(options: options).start().image.cgImage else { return nil }

        let width = map.width, height = map.height
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: space, bitmapInfo: info) else { return false }
            context.draw(map, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        let mask = TripCutout.land(rgba: pixels, width: width, height: height)
        let paper = TripCutout.paper(rgba: pixels, mask: mask, width: width, height: height, streets: streets)
        guard let provider = CGDataProvider(data: Data(paper) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: info), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        return UIImage(cgImage: image, scale: CGFloat(width) / TripBoard.size.width, orientation: .up)
    }
}
