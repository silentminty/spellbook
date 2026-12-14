import UIKit
import Vision
import CryptoKit

/// Eye-aligned face crops for People over time. Crops the face box (+40%),
/// finds the eyes with Vision landmarks, then rotates/scales so the eyes sit on
/// a fixed line. Falls back to centring the bounding box. Cached on disk.
nonisolated enum FaceAligner {
    static let outputSide: CGFloat = 440
    static let eyeLineY: CGFloat = 0.42
    static let eyeDistance: CGFloat = 0.30

    static func cacheURL(assetId: String, personId: String) -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "faces", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "\(assetId)_\(personId).jpg")
    }

    static func cached(assetId: String, personId: String) -> UIImage? {
        guard let d = try? Data(contentsOf: cacheURL(assetId: assetId, personId: personId)) else { return nil }
        return UIImage(data: d)
    }

    @concurrent static func align(image: UIImage, face unit: CGRect) async -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let W = CGFloat(cg.width), H = CGFloat(cg.height)
        // Face box in pixels, expanded by 40% and squared.
        let fb = CGRect(x: unit.minX * W, y: unit.minY * H, width: unit.width * W, height: unit.height * H)
        let side = max(fb.width, fb.height) * 1.4
        var crop = CGRect(x: fb.midX - side / 2, y: fb.midY - side / 2, width: side, height: side).integral
        crop = crop.intersection(CGRect(x: 0, y: 0, width: W, height: H))
        guard crop.width > 8, crop.height > 8, let cropped = cg.cropping(to: crop) else { return nil }

        var leftEye: CGPoint?, rightEye: CGPoint?
        let req = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cgImage: cropped, options: [:])
        try? handler.perform([req])
        let cw = CGFloat(cropped.width), ch = CGFloat(cropped.height)
        if let obs = req.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width }), let lm = obs.landmarks,
           let l = lm.leftPupil ?? lm.leftEye, let r = lm.rightPupil ?? lm.rightEye {
            func center(_ region: VNFaceLandmarkRegion2D) -> CGPoint {
                let pts = region.pointsInImage(imageSize: CGSize(width: cw, height: ch))
                guard !pts.isEmpty else { return .zero }
                let s = pts.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
                // Vision's origin is bottom-left.
                return CGPoint(x: s.x / CGFloat(pts.count), y: ch - s.y / CGFloat(pts.count))
            }
            let a = center(l), b = center(r)
            // "left" from the subject's view is on the image's right.
            leftEye = a.x < b.x ? a : b
            rightEye = a.x < b.x ? b : a
        }

        let out = outputSide
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: out, height: out), format: format)
        let src = UIImage(cgImage: cropped)
        let img = renderer.image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: out, height: out))
            let c = ctx.cgContext
            if let le = leftEye, let re = rightEye, hypot(re.x - le.x, re.y - le.y) > 4 {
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

    /// Loads (or computes and caches) the aligned crop of `personId` in `assetId`.
    static func crop(assetId: String, personId: String, client: ImmichClient, pipeline: ImagePipeline) async -> UIImage? {
        if let hit = cached(assetId: assetId, personId: personId) { return hit }
        guard let faces = try? await client.faces(assetId: assetId),
              let face = faces.first(where: { $0.person?.id == personId }) ?? faces.first,
              let image = try? await pipeline.image(assetId, .preview),
              let aligned = await align(image: image, face: face.unitRect) else { return nil }
        if let data = aligned.jpegData(compressionQuality: 0.85) {
            try? data.write(to: cacheURL(assetId: assetId, personId: personId), options: .atomic)
        }
        return aligned
    }
}
