import AVFoundation
import CoreMotion
import SwiftUI
import UIKit

/// About 20 small frames of a Live Photo's motion, decoded once on the device and kept in memory, so the Home
/// tile can show the moment for any tilt without playing video.
@MainActor enum LenticularFrames {
    static let count = 20
    private static let maxPixel: CGFloat = 480
    private static let keep = 3
    private static var cache: [String: [UIImage]] = [:]
    private static var order: [String] = []

    static func cached(_ assetID: String) -> [UIImage]? { cache[assetID] }

    static func load(_ asset: Asset, client: ImmichClient) async -> [UIImage]? {
        if let hit = cache[asset.id] { return hit }
        guard let videoID = asset.livePhotoVideoId else { return nil }
        // The player item carries the authorization (and, for pinned hosts, the proxy loader); keep it alive.
        let item = VideoPlayerFactory.item(for: client.videoURL(videoID), client: client)
        let frames = await decode(item.asset)
        withExtendedLifetime(item) {}
        guard !frames.isEmpty, !Task.isCancelled else { return nil }
        cache[asset.id] = frames
        order.removeAll { $0 == asset.id }
        order.append(asset.id)
        while order.count > keep { cache[order.removeFirst()] = nil }
        return frames
    }

    private static func decode(_ asset: AVAsset) async -> [UIImage] {
        guard let duration = try? await asset.load(.duration), duration.seconds.isFinite, duration.seconds > 0 else {
            return []
        }
        let seconds = duration.seconds
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        let tolerance = CMTime(seconds: seconds / Double(count) / 2, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        let times = (0..<count).map {
            CMTime(seconds: seconds * 0.98 * Double($0) / Double(count - 1), preferredTimescale: 600)
        }
        var images: [UIImage] = []
        for await result in generator.images(for: times) {
            if Task.isCancelled { return [] }
            if let image = try? result.image { images.append(UIImage(cgImage: image)) }
        }
        return images.count >= count / 2 ? images : []
    }
}

/// Drives the plate's turn from the phone's tilt (or the slow self-rocking), for as long as `run()` runs. The plate
/// then stands as it is, and the next run goes on from there.
@Observable final class LenticularDriver {
    private(set) var tilt = 0.0
    @ObservationIgnored private var model = LenticularTilt()
    /// How long it has run before.
    @ObservationIgnored private var elapsed = 0.0

    func run() async {
        let start = CACurrentMediaTime() - elapsed
        let orientation = Self.orientation()
        let token = SharedDeviceMotion.shared.start { [weak self] sample in
            guard let self else { return }
            tilt = model.update(angle: Self.sideAngle(sample.gravity, orientation), at: CACurrentMediaTime() - start)
        }
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(33))
            if token == nil, !Task.isCancelled { tilt = model.idle(at: CACurrentMediaTime() - start) }
        }
        if let token { SharedDeviceMotion.shared.stop(token) }
        elapsed = CACurrentMediaTime() - start
        model.rest()
        if UIAccessibility.isReduceMotionEnabled { level() }
    }

    /// Puts the plate level, to begin again from there.
    func level() {
        model = LenticularTilt()
        elapsed = 0
        tilt = 0
    }

    /// The phone's side-to-side angle in degrees, for the way the screen is turned.
    private static func sideAngle(_ gravity: CMAcceleration, _ orientation: UIInterfaceOrientation) -> Double {
        let side: Double =
            switch orientation {
            case .portraitUpsideDown: -gravity.x
            case .landscapeLeft: gravity.y
            case .landscapeRight: -gravity.y
            default: gravity.x
            }
        return asin(min(1, max(-1, side))) * 180 / .pi
    }

    private static func orientation() -> UIInterfaceOrientation {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return scene?.effectiveGeometry.interfaceOrientation ?? .portrait
    }
}

/// Today's portrait behind a ridged glass plate in a gilt rim. The plate turns a little with the tilt, a soft
/// light band slides across the ridges, and the motion frame for the tilt shows through (the photo when level).
struct LenticularPlate: View {
    let asset: Asset
    let frames: [UIImage]?
    let photoSize: CGSize
    let driver: LenticularDriver
    var imageSize: ImageSize = .thumbnail
    /// The longest side the photo is decoded at, when that is less than `imageSize`'s own.
    var maxPixel: Int? = nil
    /// False when the photo fills a tile: no gilt rim, and only the light and the moment move.
    var framed = true

    var body: some View {
        if framed {
            let tilt = driver.tilt
            plate
                .overlay(Rectangle().strokeBorder(Color.black.opacity(0.4), lineWidth: 1.5))
                .padding(5)
                .background(LivePortraitGalleryStyle.gilt, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                .rotation3DEffect(.degrees(tilt * 18), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
                .shadow(color: .black.opacity(0.6), radius: 9, x: -tilt * 6, y: 9)
                .shadow(color: Color(hex: 0xF3D48A).opacity(0.18 + abs(tilt) * 0.25), radius: 14)
                .accessibilityHidden(true)
        } else {
            plate.accessibilityHidden(true)
        }
    }

    private var plate: some View {
        let tilt = driver.tilt
        let index = frames.flatMap { LenticularTilt.frame(for: tilt, count: $0.count) }
        return ZStack {
            AssetImage(
                id: asset.id, thumbhash: asset.thumbhash, size: imageSize, maxPixel: maxPixel,
                progressive: imageSize != .thumbnail)
            if let frames, let index {
                Image(uiImage: frames[index])
                    .resizable()
                    .scaledToFill()
                    .frame(width: photoSize.width, height: photoSize.height)
            }
            LenticularRidges()
            lightBand(tilt: tilt)
        }
        .frame(width: photoSize.width, height: photoSize.height)
        .clipped()
    }

    private func lightBand(tilt: Double) -> some View {
        LinearGradient(
            colors: [.clear, .white.opacity(0.26), .white.opacity(0.08), .clear],
            startPoint: .leading, endPoint: .trailing
        )
        .frame(width: photoSize.width * 0.5, height: photoSize.height * 1.6)
        .rotationEffect(.degrees(14))
        .offset(x: tilt * photoSize.width * 0.65)
        .blendMode(.screen)
        .allowsHitTesting(false)
    }
}

/// The plate's lenticular ridges: fine vertical lines, light and dark. They are one small picture, repeated: a
/// `Canvas` here is drawn again each time the plate turns, and Home stutters.
private struct LenticularRidges: View {
    var body: some View {
        Image(uiImage: Self.ridges)
            .resizable(resizingMode: .tile)
            .allowsHitTesting(false)
    }

    /// Five ridges, 3.2 points each, so that they end on a whole pixel.
    private static let ridges = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16)).image { context in
        for ridge in 0..<5 {
            let x = CGFloat(ridge) * 3.2
            UIColor.white.withAlphaComponent(0.09).setFill()
            context.fill(CGRect(x: x, y: 0, width: 0.8, height: 16), blendMode: .normal)
            UIColor.black.withAlphaComponent(0.12).setFill()
            context.fill(CGRect(x: x + 1.6, y: 0, width: 0.8, height: 16), blendMode: .normal)
        }
    }
}
