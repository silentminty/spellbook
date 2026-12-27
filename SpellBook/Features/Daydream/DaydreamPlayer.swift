import SwiftUI
import UIKit

/// Only the canvas observes the fractional position. The rest of the page changes
/// at photo boundaries or when a control changes state.
@Observable final class DaydreamPlayer: NSObject {
    let track: DaydreamTrack
    private(set) var position: Double
    private(set) var index: Int
    private(set) var playing = false
    private(set) var resting = true
    private(set) var pictures: [String: Picture] = [:]
    private(set) var failed: String?
    /// The Home tile's picture of the photo the page opened on, until its own is there.
    private var borrowed: (assetID: String, picture: Picture)?

    struct Picture {
        let image: UIImage
        /// The faces to keep in view.
        let faces: [CGRect]
        /// The same photo, blurred. Only with picked people: it fills the screen when the photo gets smaller to fit them all.
        var backdrop: UIImage?
    }

    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var from = 0.0
    @ObservationIgnored private var target = 0
    @ObservationIgnored private var start = 0.0
    @ObservationIgnored private var duration = 0.0
    @ObservationIgnored private var origin: Double?

    init(photos: [Asset], opening: Int) {
        track = DaydreamTrack(minutes: photos.map { LocalClock.minuteOfDay($0.localDate) })
        index = opening
        position = Double(opening)
    }

    func begin(with picture: Picture, of assetID: String) {
        borrowed = (assetID, picture)
    }

    /// The loaded pictures, and the borrowed one while its own isn't there.
    var available: [String: Picture] {
        guard let borrowed, pictures[borrowed.assetID] == nil else { return pictures }
        return pictures.merging([borrowed.assetID: borrowed.picture]) { own, _ in own }
    }

    func picture(of assetID: String) -> Picture? { available[assetID] }

    func beginDrag() {
        guard origin == nil else { return }
        stop()
        origin = position
        resting = false
    }

    func swipe(_ distance: Double) {
        beginDrag()
        let base = origin ?? position
        move(to: base + min(1, max(-1, distance)))
    }

    func scrub(fraction: Double) {
        beginDrag()
        move(to: track.position(at: 300 + 1140 * fraction))
    }

    private func move(to value: Double) {
        position = track.clamp(value)
        let nearest = Int(position.rounded())
        if index != nearest { index = nearest }
    }

    func settle(momentum: Double = 0, reduced: Bool) {
        origin = nil
        let extra = min(0.45, max(-0.45, momentum))
        travel(to: Int((position + extra).rounded()), reduced: reduced)
    }

    func stop() {
        link?.invalidate()
        link = nil
        origin = nil
        playing = false
    }

    /// The system can take a drag over (going back, for one) without ending it. Don't rest halfway.
    func finishDrag(reduced: Bool) {
        if origin != nil { settle(reduced: reduced) }
    }

    func pause() {
        stop()
        move(to: Double(index))
        resting = true
    }

    func step(_ delta: Int, reduced: Bool) {
        stop()
        travel(to: index + delta, reduced: reduced)
    }

    func togglePlayback() {
        let wasPlaying = playing
        pause()
        guard !wasPlaying, track.minutes.count > 1 else { return }
        if index == track.minutes.count - 1 { move(to: 0) }
        playing = true
    }

    func travel(to destination: Int, reduced: Bool) {
        link?.invalidate()
        target = Int(track.clamp(Double(destination)))
        if position == Double(target) {
            resting = true
            return
        }
        resting = false
        from = position
        duration = playing ? 0.95 : 0.26
        if reduced { duration = 0.26 }
        start = CACurrentMediaTime()
        let timer = CADisplayLink(target: self, selector: #selector(frame))
        timer.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        timer.add(to: .main, forMode: .common)
        link = timer
    }

    @objc private func frame() {
        let t = min(1, (CACurrentMediaTime() - start) / duration)
        move(to: from + (Double(target) - from) * t * t * (3 - 2 * t))
        if t >= 1 {
            link?.invalidate()
            link = nil
            move(to: Double(target))
            resting = true
            if index == track.minutes.count - 1 { playing = false }
        }
    }

    /// A long scrub can cross every dot. Wait for the finger to slow before
    /// requesting a preview and only warm a neighbor once the photo settles.
    func load(_ photos: [Asset], pipeline: ImagePipeline, faces: DaydreamFaces) async {
        let current = index
        let shown = photos[current].id
        let next = photos[safe: current + 1]?.id
        if !resting && !playing {
            do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
        }
        guard !Task.isCancelled else { return }
        failed = nil
        // The index changes halfway between two photos, so the one behind can still be on screen.
        let behind = photos[safe: current - 1]?.id
        pictures = pictures.filter { [behind, shown, next].contains($0.key) }
        // Playing rests too briefly to start on the next photo only then.
        for id in [shown, resting || playing ? next : nil].compactMap({ $0 }) where pictures[id] == nil {
            guard !Task.isCancelled else { return }
            do {
                async let known = faces.known(in: id)
                let image = try await pipeline.image(id, .preview)
                let boxes = await DaydreamFaces.choose(known, in: image)
                let backdrop = await known.isEmpty ? nil : DaydreamFaces.backdrop(image)
                guard !Task.isCancelled else { return }
                pictures[id] = Picture(image: image, faces: boxes, backdrop: backdrop)
            } catch {
                if !Task.isCancelled && id == shown { failed = id }
                return
            }
        }
    }

    /// Playing gives a slow connection a moment to bring the next photo.
    func waitForNext(_ photos: [Asset]) async throws {
        guard let next = photos[safe: index + 1]?.id else { return }
        for _ in 0..<40 where pictures[next] == nil { try await Task.sleep(for: .milliseconds(100)) }
    }
}
