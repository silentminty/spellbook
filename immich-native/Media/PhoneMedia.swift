import AVFoundation
import CryptoKit
import Photos
import UIKit

/// Pictures, videos and files of photos that are only in this phone's Apple Photos.
nonisolated enum PhoneMedia {
    enum Failure: Error { case notFound }

    /// A video handed from Apple Photos to the player. Nobody else holds on to it.
    struct Video: @unchecked Sendable { let asset: AVAsset }

    static func asset(_ localIdentifier: String) -> PHAsset? {
        PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil).firstObject
    }

    /// `maxPixel` limits the longest side, as in `ImagePipeline.image`.
    @concurrent static func image(_ localIdentifier: String, _ size: ImageSize, maxPixel: Int?) async throws -> UIImage
    {
        guard let asset = asset(localIdentifier) else { throw Failure.notFound }
        let side: CGFloat? =
            switch size {
            case .thumbnail: 320
            case .preview: 1440
            case .fullsize: nil
            }
        let limit = maxPixel.map { min(CGFloat($0), side ?? .greatestFiniteMagnitude) } ?? side
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        let image: UIImage? = await withCheckedContinuation { done in
            PHImageManager.default().requestImage(
                for: asset, targetSize: limit.map { CGSize(width: $0, height: $0) } ?? PHImageManagerMaximumSize,
                // A thumbnail covers its tile, so its short side counts.
                contentMode: size == .thumbnail && maxPixel == nil ? .aspectFill : .aspectFit, options: options
            ) { image, info in
                // With this delivery mode the picture comes once; a rough one first would resume twice.
                if info?[PHImageResultIsDegradedKey] as? Bool == true { return }
                done.resume(returning: image)
            }
        }
        guard let image else { throw Failure.notFound }
        return await image.byPreparingForDisplay() ?? image
    }

    /// The video, or a Live Photo's motion.
    @concurrent static func video(_ localIdentifier: String) async -> Video? {
        guard let asset = asset(localIdentifier) else { return nil }
        if asset.mediaType == .image { return await motion(of: asset) }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic
        return await withCheckedContinuation { done in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { video, _, _ in
                done.resume(returning: video.map(Video.init))
            }
        }
    }

    private static func motion(of asset: PHAsset) async -> Video? {
        let resources = PHAssetResource.assetResources(for: asset)
        guard
            let motion = resources.first(where: { $0.type == .fullSizePairedVideo })
                ?? resources.first(where: { $0.type == .pairedVideo })
        else { return nil }
        let version = "\(asset.localIdentifier)|\(asset.modificationDate?.timeIntervalSince1970 ?? 0)"
        let name = SHA256.hash(data: Data(version.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        let file = FileManager.default.temporaryDirectory.appending(path: "phone-live-\(name).mov")
        if !FileManager.default.fileExists(atPath: file.path) {
            // Written elsewhere first, so that half a file is never played.
            let part = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
            do {
                try await write(motion, to: part)
                try? FileManager.default.moveItem(at: part, to: file)
            } catch {
                return nil
            }
        }
        return Video(asset: AVURLAsset(url: file))
    }

    /// Writes the photo or video as it looks in Apple Photos (edits included) into `folder`.
    @concurrent static func export(_ localIdentifier: String, to folder: URL) async throws -> URL {
        guard let asset = asset(localIdentifier) else { throw Failure.notFound }
        let resources = PHAssetResource.assetResources(for: asset)
        let wanted: [PHAssetResourceType] =
            asset.mediaType == .video ? [.fullSizeVideo, .video] : [.fullSizePhoto, .photo]
        guard let resource = wanted.lazy.compactMap({ type in resources.first { $0.type == type } }).first else {
            throw Failure.notFound
        }
        // An edited version is called "FullSizeRender"; the original has the name people know.
        let original = resources.first { $0.type == .photo || $0.type == .video } ?? resource
        let name = (original.originalFilename as NSString).deletingPathExtension
        let suffix = (resource.originalFilename as NSString).pathExtension
        var file = folder.appending(path: "\(name).\(suffix)")
        if FileManager.default.fileExists(atPath: file.path) {
            file = folder.appending(path: "\(name)-\(UUID().uuidString.prefix(4)).\(suffix)")
        }
        try await write(resource, to: file)
        return file
    }

    private static func write(_ resource: PHAssetResource, to file: URL) async throws {
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        try await PHAssetResourceManager.default().writeData(for: resource, toFile: file, options: options)
    }
}
