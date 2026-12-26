import UIKit
import Vision
import CryptoKit

/// Locates eyes with Vision in an expanded face box. The portrait uses the midpoint
/// to position the full photo, while square crops can rotate and scale to a fixed eye line.
nonisolated enum FaceAligner {
    static let outputSide: CGFloat = 440
    static let eyeLineY: CGFloat = 0.42
    static let eyeDistance: CGFloat = 0.30

    static func cacheURL(assetId: String, personId: String) -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(
            path: "faces", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "\(assetId)_\(personId).jpg")
    }

    static func cached(assetId: String, personId: String) -> UIImage? {
        guard let d = try? Data(contentsOf: cacheURL(assetId: assetId, personId: personId)) else { return nil }
        return UIImage(data: d)
    }

    @concurrent static func align(image: UIImage, face unit: CGRect) async -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        guard let region = faceRegion(in: cg, face: unit) else { return nil }
        let cropped = region.image
        let eyes = detectEyes(in: cropped)
        let cw = CGFloat(cropped.width), ch = CGFloat(cropped.height)

        let out = outputSide
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: out, height: out), format: format)
        let src = UIImage(cgImage: cropped)
        let img = renderer.image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: out, height: out))
            let c = ctx.cgContext
            if let (le, re) = eyes, hypot(re.x - le.x, re.y - le.y) > 4 {
                let dist = hypot(re.x - le.x, re.y - le.y)
                let angle = atan2(re.y - le.y, re.x - le.x)
                let scale = (out * eyeDistance) / dist
                let mid = CGPoint(x: (le.x + re.x) / 2, y: (le.y + re.y) / 2)
                c.translateBy(x: out / 2, y: out * eyeLineY)
                c.rotate(by: -angle)
                c.scaleBy(x: scale, y: scale)
                c.translateBy(x: -mid.x, y: -mid.y)
                src.draw(in: CGRect(x: 0, y: 0, width: cw, height: ch))
            } else {
                // Fallback: center the bounding box.
                let s = out / min(cw, ch)
                src.draw(in: CGRect(x: (out - cw * s) / 2, y: (out - ch * s) / 2, width: cw * s, height: ch * s))
            }
        }
        return img
    }

    /// Returns the eyes' midpoint in unit coordinates in the upright, uncropped photo.
    @concurrent static func eyeCenter(in image: UIImage, face: CGRect) async -> CGPoint? {
        let upright: UIImage
        if image.imageOrientation == .up {
            upright = image
        } else {
            upright = UIGraphicsImageRenderer(size: image.size).image { _ in
                image.draw(at: .zero)
            }
        }
        guard let cg = upright.cgImage, let region = faceRegion(in: cg, face: face) else { return nil }
        let target = CGPoint(
            x: face.midX * CGFloat(cg.width) - region.rect.minX,
            y: face.midY * CGFloat(cg.height) - region.rect.minY)
        guard let (left, right) = detectEyes(in: region.image, near: target) else { return nil }
        let center = CGPoint(
            x: (left.x + right.x) / 2 + region.rect.minX,
            y: (left.y + right.y) / 2 + region.rect.minY)
        return CGPoint(x: center.x / CGFloat(cg.width), y: center.y / CGFloat(cg.height))
    }

    /// The largest face Vision finds, in unit coordinates of the upright photo (origin top-left). Used when the
    /// server has no face box for a photo yet.
    @concurrent static func largestFace(in image: UIImage) async -> CGRect? {
        await faces(in: image).max { $0.width < $1.width }
    }

    /// Every face Vision finds, in the same coordinates.
    @concurrent static func faces(in image: UIImage) async -> [CGRect] {
        let upright: UIImage
        if image.imageOrientation == .up {
            upright = image
        } else {
            upright = UIGraphicsImageRenderer(size: image.size).image { _ in image.draw(at: .zero) }
        }
        guard let cg = upright.cgImage else { return [] }
        let request = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
        return (request.results ?? []).map(\.boundingBox).filter { $0.width > 0.02 }.map {
            // Vision's origin is bottom-left.
            CGRect(x: $0.minX, y: 1 - $0.maxY, width: $0.width, height: $0.height)
        }
    }

    private static func faceRegion(in image: CGImage, face: CGRect) -> (image: CGImage, rect: CGRect)? {
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let pixels = CGRect(
            x: face.minX * width, y: face.minY * height,
            width: face.width * width, height: face.height * height)
        let side = max(pixels.width, pixels.height) * 1.4
        let expanded = CGRect(x: pixels.midX - side / 2, y: pixels.midY - side / 2, width: side, height: side)
        let rect = expanded.integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard rect.width > 8, rect.height > 8, let cropped = image.cropping(to: rect) else { return nil }
        return (cropped, rect)
    }

    private static func detectEyes(in image: CGImage, near target: CGPoint? = nil) -> (CGPoint, CGPoint)? {
        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try? handler.perform([request])
        let size = CGSize(width: image.width, height: image.height)
        let observation: VNFaceObservation?
        if let target {
            func distance(_ face: VNFaceObservation) -> CGFloat {
                let box = face.boundingBox
                return hypot(box.midX * size.width - target.x, (1 - box.midY) * size.height - target.y)
            }
            observation = request.results?.min { distance($0) < distance($1) }
        } else {
            observation = request.results?.max { $0.boundingBox.width < $1.boundingBox.width }
        }
        guard let landmarks = observation?.landmarks,
            let left = landmarks.leftPupil ?? landmarks.leftEye,
            let right = landmarks.rightPupil ?? landmarks.rightEye
        else { return nil }

        func center(_ region: VNFaceLandmarkRegion2D) -> CGPoint? {
            let points = region.pointsInImage(imageSize: size)
            guard !points.isEmpty else { return nil }
            let sum = points.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
            // Vision's origin is bottom-left.
            return CGPoint(x: sum.x / CGFloat(points.count), y: size.height - sum.y / CGFloat(points.count))
        }
        guard let a = center(left), let b = center(right) else { return nil }
        return a.x < b.x ? (a, b) : (b, a)
    }

    /// Loads (or computes and caches) the aligned crop of `personId` in `assetId`.
    static func crop(assetId: String, personId: String, client: ImmichClient, pipeline: ImagePipeline) async -> UIImage?
    {
        if let hit = cached(assetId: assetId, personId: personId) { return hit }
        guard let faces = try? await client.faces(assetId: assetId),
            let face = faces.first(where: { $0.person?.id == personId }) ?? faces.first,
            let image = try? await pipeline.image(assetId, .preview),
            let aligned = await align(image: image, face: face.unitRect)
        else { return nil }
        if let data = aligned.jpegData(compressionQuality: 0.85) {
            try? data.write(to: cacheURL(assetId: assetId, personId: personId), options: .atomic)
        }
        return aligned
    }
}

/// The largest face of the pictures in use, so a tile and its page crop the same picture alike from the start. A
/// picture is forgotten when nobody shows it anymore.
@MainActor enum KnownFaces {
    private final class Answer {
        let face: CGRect?
        init(_ face: CGRect?) { self.face = face }
    }

    private static let answers = NSMapTable<UIImage, Answer>(
        keyOptions: [.weakMemory, .objectPointerPersonality], valueOptions: .strongMemory)

    /// Nil when there is no face, and also before anyone has looked for one.
    static func known(in image: UIImage?) -> CGRect? { image.flatMap { answers.object(forKey: $0)?.face } }

    static func largest(in image: UIImage) async -> CGRect? {
        if let answer = answers.object(forKey: image) { return answer.face }
        let face = await FaceAligner.largestFace(in: image)
        if !Task.isCancelled { answers.setObject(Answer(face), forKey: image) }
        return face
    }
}
