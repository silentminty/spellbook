import SwiftUI
import UIKit

struct EchoesRadioBackdrop: View {
    let station: EchoesTuning.Station?
    let reveal: Double
    let level: Double
    let showStatic: Bool
    let flightAnchor: PhotoFlightAnchor

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack {
                Color(hex: 0x14100F)
                if let station {
                    EchoesRadioPhoto(recording: station.clip.recording, size: size, flightAnchor: flightAnchor)
                        .saturation(reduceMotion ? 1 : reveal)
                        .blur(radius: reduceMotion ? 0 : 24 * (1 - reveal))
                        .scaleEffect(reduceMotion ? 1 : 1 + 0.025 * level)
                        .opacity(reduceMotion ? 1 : 0.17 + 0.83 * reveal)
                        .id(station.id)
                        .transition(.opacity)
                }
                if showStatic, !reduceMotion, station != nil {
                    EchoesStatic().opacity(0.85 * (1 - reveal))
                }
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.32), location: 0),
                        .init(color: .clear, location: 0.24),
                        .init(color: .black.opacity(0.15), location: 0.44),
                        .init(color: Color(hex: 0x080605).opacity(0.94), location: 0.69),
                        .init(color: Color(hex: 0x080605), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            // Only the part above the dark: that is where the photo can be seen.
            .background(alignment: .top) {
                PhotoFlightAnchorView(anchor: flightAnchor).frame(height: size.height * 0.62)
            }
        }
        .accessibilityHidden(true)
    }
}

struct EchoesStatic: View {
    @State private var grain: [CGImage] = []
    private static let frames = Task.detached(priority: .utility) { await makeGrain() }

    var body: some View {
        Group {
            if !grain.isEmpty {
                TimelineView(.periodic(from: .now, by: 0.09)) { tick in
                    let n = Int(tick.date.timeIntervalSinceReferenceDate / 0.09) % grain.count
                    Image(decorative: grain[n], scale: 1)
                        .resizable()
                        .interpolation(.none)
                        .blendMode(.softLight)
                }
            }
        }
        .task { grain = await Self.frames.value }
        .accessibilityHidden(true)
    }

    @concurrent nonisolated private static func makeGrain() async -> [CGImage] {
        let side = 128
        let colors = CGColorSpaceCreateDeviceGray()
        var rng = SeededGenerator(seed: 187)
        return (0..<5).compactMap { _ in
            let data = Data((0..<(side * side)).map { _ in UInt8.random(in: 0...255, using: &rng) })
            guard let source = CGDataProvider(data: data as CFData) else { return nil }
            return CGImage(
                width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: side,
                space: colors, bitmapInfo: [], provider: source, decode: nil,
                shouldInterpolate: false, intent: .defaultIntent)
        }
    }
}

private struct EchoesRadioPhoto: View {
    let recording: EchoesRules.Recording
    let size: CGSize
    let flightAnchor: PhotoFlightAnchor

    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var photo: UIImage?
    @State private var face: CGRect?

    private func pose(_ image: UIImage) -> PhotoFlightPose {
        let focus = face.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: 0.5, y: 0.5)
        let anchor = CGPoint(x: 0.5, y: face == nil ? 0.5 : 0.31)
        return PhotoFlightPose(
            assetID: recording.assetID, image: image,
            frame: SpinProjector.fillRect(
                image: image.size, in: CGRect(origin: .zero, size: size),
                focus: focus, anchor: anchor))
    }

    var body: some View {
        let pose = (photo ?? session.pipeline.bestCached(recording.assetID)).map(pose)
        ZStack {
            if let pose {
                let image = pose.image, crop = pose.frame
                Image(uiImage: image)
                    .resizable()
                    .frame(width: crop.width, height: crop.height)
                    .position(x: crop.midX, y: crop.midY)
            } else if let hash = recording.thumbhash, let placeholder = Thumbhash.image(base64: hash) {
                Image(uiImage: placeholder)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .onChange(of: pose, initial: true) { flightAnchor.pose = pose }
        .task(id: recording.assetID) {
            let preview = try? await session.pipeline.image(recording.assetID, .preview)
            guard !Task.isCancelled else { return }
            let image: UIImage?
            if let cached = preview ?? session.pipeline.bestCached(recording.assetID) {
                image = cached
            } else {
                image = try? await session.pipeline.image(recording.assetID, .thumbnail)
            }
            guard !Task.isCancelled, let image else { return }
            photo = image
            let face = await FaceAligner.largestFace(in: image)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) {
                self.face = face
            }
        }
    }
}
