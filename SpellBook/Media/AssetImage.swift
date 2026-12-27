import SwiftUI
import UIKit

/// Thumbhash placeholder → cached/loaded image, decoded off-main.
/// Cancels its request when the view disappears.
struct AssetImage: View {
    let id: String
    var thumbhash: String?
    var size: ImageSize = .thumbnail
    /// Decode a smaller copy for tiny tiles (longest side in pixels); see `ImagePipeline.image`.
    var maxPixel: Int? = nil
    var contentMode: ContentMode = .fill
    /// Show the thumbnail first while a larger size loads.
    var progressive = false
    var onLoad: ((UIImage) -> Void)? = nil

    @Environment(Session.self) private var session
    @State private var loaded: (key: String, image: UIImage)?

    private var key: String { ImagePipeline.key(id, size, maxPixel: maxPixel) }

    var body: some View {
        let pipeline = session.pipeline
        let current: UIImage? =
            (loaded?.key == key ? loaded?.image : nil)
            ?? pipeline.cached(id, size, maxPixel: maxPixel)
            ?? (maxPixel != nil ? pipeline.cached(id, size) : nil)
            ?? (size != .thumbnail ? (pipeline.cached(id, .preview) ?? pipeline.cached(id, .thumbnail)) : nil)

        Color.clear
            .overlay {
                if let current {
                    image(current)
                } else if let thumbhash, let ph = Thumbhash.image(base64: thumbhash) {
                    image(ph)
                } else {
                    Rectangle().fill(Color.white.opacity(0.06))
                }
            }
            .clipped()
            .task(id: key) {
                if let hit = pipeline.cached(id, size, maxPixel: maxPixel)
                    ?? (maxPixel != nil ? pipeline.cached(id, size) : nil)
                {
                    loaded = (key, hit)
                    onLoad?(hit)
                    return
                }
                if progressive, size != .thumbnail, pipeline.cached(id, .thumbnail) == nil {
                    if let t = try? await pipeline.image(id, .thumbnail), !Task.isCancelled, loaded?.key != key {
                        loaded = (ImagePipeline.key(id, .thumbnail), t)
                    }
                }
                // A failed load (network hiccup, busy server) is retried while the view is still on screen;
                // otherwise the tile would keep its placeholder until it scrolled away and back.
                for delay in [0, 500, 2000] {
                    if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
                    if Task.isCancelled { return }
                    guard let img = try? await pipeline.image(id, size, maxPixel: maxPixel) else { continue }
                    if Task.isCancelled { return }
                    withAnimation(.easeOut(duration: 0.18)) { loaded = (key, img) }
                    onLoad?(img)
                    return
                }
            }
    }

    @ViewBuilder private func image(_ ui: UIImage) -> some View {
        if contentMode == .fill {
            Image(uiImage: ui).resizable().interpolation(.medium).scaledToFill()
        } else {
            Image(uiImage: ui).resizable().interpolation(.medium).scaledToFit()
        }
    }
}

/// Circular person thumbnail from `/people/{id}/thumbnail`.
struct PersonAvatar: View {
    let personId: String
    var size: CGFloat = 56
    @Environment(Session.self) private var session
    @State private var image: UIImage?

    var body: some View {
        let current = image ?? session.pipeline.cachedPerson(personId)
        ZStack {
            Circle().fill(Color.white.opacity(0.08))
            if let current {
                Image(uiImage: current).resizable().scaledToFill()
            } else {
                Image(systemName: "person.fill").font(.system(size: size * 0.4)).foregroundStyle(.white.opacity(0.4))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .task(id: personId) {
            if current != nil { return }
            image = try? await session.pipeline.personThumbnail(personId)
        }
    }
}
