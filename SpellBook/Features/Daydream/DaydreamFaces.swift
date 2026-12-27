import CoreImage
import UIKit

/// The faces to keep in view in Daydream's photos: the picked people, or else everyone in the foreground.
struct DaydreamFaces {
    let store: PeopleStore
    let people: [String]

    func known(in photo: String) async -> [CGRect] { await store.faceBoxes(in: photo, for: people) }

    /// A small blurred copy, made once per photo so drawing a frame costs no blur.
    @concurrent nonisolated static func backdrop(_ image: UIImage) async -> UIImage? {
        let scale = 200 / max(image.size.width, image.size.height, 1)
        let size = CGSize(width: max(1, image.size.width * scale), height: max(1, image.size.height * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let input = CIImage(image: small) else { return nil }
        let blurred = input.clampedToExtent().applyingGaussianBlur(sigma: 9).cropped(to: input.extent)
        return CIContext().createCGImage(blurred, from: input.extent).map { UIImage(cgImage: $0) }
    }

    /// Vision can't tell who is who, so it only fills in when the server knows nothing.
    static func choose(_ known: [CGRect], in image: UIImage) async -> [CGRect] {
        guard known.isEmpty else { return known }
        return DaydreamFraming.foreground(await FaceAligner.faces(in: image))
    }
}
