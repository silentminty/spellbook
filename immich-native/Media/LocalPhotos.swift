import Foundation
import Photos
import CryptoKit

/// This iPhone's Apple Photos copies of server assets, so deleting a photo in
/// SpellBook can delete it on the phone too (like the official Immich app).
///
/// Immich 3.4.2 identifies an upload only by the SHA-1 of its file. Rather than
/// hash the whole phone library, we fetch the phone's photos taken within a
/// couple of minutes of the asset (usually one to three) and hash only those.
nonisolated enum LocalPhotos {
    /// What we know about a server asset that may also be on the phone.
    struct Target: Sendable {
        let assetID: String
        /// Base64 SHA-1 of the original file, as the server reports it.
        let checksum: String
        /// UTC capture time (`fileCreatedAt`).
        let created: Date
        let isVideo: Bool
        let fileName: String
    }

    /// How far the phone's capture time may drift from the server's.
    static let window: TimeInterval = 120

    static var hasAccess: Bool {
        let s = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        return s == .authorized || s == .limited
    }

    /// Asks for access the first time only; afterwards returns the stored answer.
    static func requestAccessIfNeeded() async -> Bool {
        if PHPhotoLibrary.authorizationStatus(for: .readWrite) == .notDetermined {
            _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        return hasAccess
    }

    /// Server asset id → local identifier of the matching Apple Photos asset.
    static func matches(_ targets: [Target]) async -> [String: String] {
        guard hasAccess else { return [:] }
        var out: [String: String] = [:]
        var used = Set<String>()
        for t in targets {
            if Task.isCancelled { break }
            for c in candidates(for: t) where !used.contains(c.localIdentifier) {
                if await fileHashes(of: c).contains(t.checksum) {
                    out[t.assetID] = c.localIdentifier
                    used.insert(c.localIdentifier)
                    break
                }
            }
        }
        return out
    }

    /// Deletes the given Apple Photos assets. iOS asks the user first; returns
    /// false if they declined (or the change failed).
    static func delete(localIdentifiers ids: [String]) async -> Bool {
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        guard assets.count > 0 else { return false }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets)
            }
            return true
        } catch {
            return false
        }
    }

    // MARK: Matching

    /// Phone assets of the same kind taken near the same moment, those with the
    /// same file name first, then nearest in time.
    private static func candidates(for t: Target) -> [PHAsset] {
        let opts = PHFetchOptions()
        opts.predicate = NSPredicate(
            format: "creationDate >= %@ AND creationDate <= %@ AND mediaType == %d",
            t.created.addingTimeInterval(-window) as NSDate,
            t.created.addingTimeInterval(window) as NSDate,
            (t.isVideo ? PHAssetMediaType.video : .image).rawValue)
        opts.includeHiddenAssets = true
        let result = PHAsset.fetchAssets(with: opts)
        var list: [PHAsset] = []
        result.enumerateObjects { a, _, _ in list.append(a) }
        let name = t.fileName.lowercased()
        func sameName(_ a: PHAsset) -> Bool {
            PHAssetResource.assetResources(for: a).contains { $0.originalFilename.lowercased() == name }
        }
        func gap(_ a: PHAsset) -> TimeInterval { abs((a.creationDate ?? .distantPast).timeIntervalSince(t.created)) }
        return list.sorted { a, b in
            let na = sameName(a), nb = sameName(b)
            return na != nb ? na : gap(a) < gap(b)
        }
    }

    /// Base64 SHA-1 of each original file of the asset (the original photo or
    /// video, and an edited full-size version if there is one).
    private static func fileHashes(of asset: PHAsset) async -> Set<String> {
        let wanted: [PHAssetResourceType] = [.photo, .video, .fullSizePhoto, .fullSizeVideo]
        var out = Set<String>()
        for r in PHAssetResource.assetResources(for: asset) where wanted.contains(r.type) {
            if let h = await sha1(r) { out.insert(h) }
        }
        return out
    }

    /// The checksums of every file Immich could have been given for this asset. Nil when one of them couldn't be read,
    /// for example because it is in iCloud and mustn't be downloaded now.
    static func checksums(of asset: PHAsset, allowsDownload: Bool) async -> [String]? {
        let wanted: [PHAssetResourceType] =
            asset.mediaType == .video
            ? [.video, .fullSizeVideo] : [.photo, .alternatePhoto, .fullSizePhoto]
        var checksums: [String] = []
        for resource in PHAssetResource.assetResources(for: asset) where wanted.contains(resource.type) {
            guard let checksum = await sha1(resource, allowsDownload: allowsDownload) else { return nil }
            checksums.append(checksum)
        }
        return checksums.isEmpty ? nil : checksums
    }

    private static func sha1(_ resource: PHAssetResource, allowsDownload: Bool = true) async -> String? {
        await withCheckedContinuation { cont in
            let hasher = Hasher()
            let opts = PHAssetResourceRequestOptions()
            opts.isNetworkAccessAllowed = allowsDownload  // the original may be in iCloud
            PHAssetResourceManager.default().requestData(for: resource, options: opts) { chunk in
                hasher.sha1.update(data: chunk)
            } completionHandler: { error in
                cont.resume(returning: error == nil ? Data(hasher.sha1.finalize()).base64EncodedString() : nil)
            }
        }
    }

    /// Chunks arrive in order on one queue, so the hasher is never shared.
    private final class Hasher: @unchecked Sendable {
        var sha1 = Insecure.SHA1()
    }
}
