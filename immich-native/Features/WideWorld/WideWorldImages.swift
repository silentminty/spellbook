import UIKit

/// The pictures for the Wide world page, from the roughest to the sharpest, so there is never a blank wall.
@MainActor enum WideWorldImages {
    /// The longest side a picture is decoded at.
    static let maxPixel = 8192

    /// The best picture there is without asking the server: the sharpest cached one, else the thumbhash.
    static func cached(_ asset: Asset, pipeline: ImagePipeline) -> UIImage? {
        pipeline.cached(asset.id, .fullsize, maxPixel: maxPixel)
            ?? pipeline.cached(asset.id, .preview, maxPixel: maxPixel)
            ?? pipeline.bestCached(asset.id)
            ?? asset.thumbhash.flatMap { Thumbhash.image(base64: $0) }
    }

    /// Loads the preview, then the full size when the preview has fewer than `neededHeight` pixels from top to
    /// bottom. `show` gets each picture that is at least as sharp as the last.
    static func load(_ asset: Asset, pipeline: ImagePipeline, neededHeight: Double, show: (UIImage) -> Void) async {
        var sharpest = 0.0
        func offer(_ image: UIImage) {
            let height = image.size.height * image.scale
            guard !Task.isCancelled, height >= sharpest else { return }
            sharpest = height
            show(image)
        }
        if let image = cached(asset, pipeline: pipeline) {
            offer(image)
        }
        // The thumbhash counts for nothing against a real picture, however small.
        sharpest = pipeline.bestCached(asset.id) == nil ? 0 : sharpest
        if sharpest == 0, let thumbnail = try? await pipeline.image(asset.id, .thumbnail) { offer(thumbnail) }
        // A failed load (network hiccup, busy server) is retried while the page shows this photo.
        for delay in [0, 500, 2000] {
            if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
            if Task.isCancelled { return }
            guard let preview = try? await pipeline.image(asset.id, .preview, maxPixel: maxPixel) else { continue }
            offer(preview)
            break
        }
        guard !Task.isCancelled, sharpest < neededHeight,
              let full = try? await pipeline.image(asset.id, .fullsize, maxPixel: maxPixel) else { return }
        offer(full)
    }
}
