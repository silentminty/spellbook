import Foundation
import Photos

/// The recent photos of this phone. Tests use a stand-in.
nonisolated protocol PhoneLibrary: Sendable {
    /// `asks`: iOS may ask for access, which it does only once.
    func hasAccess(asks: Bool) async -> Bool
    func photos(since date: Date) async -> [PhoneLibraryPhoto]
    /// The SHA-1 of each original and edited file. Nil when one of them couldn't be read, so nothing is known.
    func checksums(of localIdentifier: String, allowsDownload: Bool) async -> [String]?
}

nonisolated struct PhoneLibraryPhoto: Sendable, Equatable {
    let localIdentifier: String
    let modified: Date?
    let asset: Asset
}

/// Apple Photos.
nonisolated struct ApplePhotosLibrary: PhoneLibrary {
    func hasAccess(asks: Bool) async -> Bool {
        asks ? await LocalPhotos.requestAccessIfNeeded() : LocalPhotos.hasAccess
    }

    /// Newest first. Hidden photos and albums shared with you are left out.
    @concurrent func photos(since date: Date) async -> [PhoneLibraryPhoto] {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(
            format: "creationDate >= %@ AND (mediaType == %d OR mediaType == %d)", date as NSDate,
            PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.includeAssetSourceTypes = [.typeUserLibrary]
        var photos: [PhoneLibraryPhoto] = []
        PHAsset.fetchAssets(with: options).enumerateObjects { photo, _, _ in
            guard let asset = Self.asset(photo) else { return }
            photos.append(
                PhoneLibraryPhoto(
                    localIdentifier: photo.localIdentifier, modified: photo.modificationDate, asset: asset))
        }
        return photos
    }

    @concurrent func checksums(of localIdentifier: String, allowsDownload: Bool) async -> [String]? {
        guard let photo = PhoneMedia.asset(localIdentifier) else { return nil }
        return await LocalPhotos.checksums(of: photo, allowsDownload: allowsDownload)
    }

    private static func asset(_ photo: PHAsset) -> Asset? {
        guard let created = photo.creationDate else { return nil }
        let id = Asset.phoneID(photo.localIdentifier)
        let isVideo = photo.mediaType == .video
        let place = photo.location?.coordinate
        return Asset(
            id: id, fileCreatedAt: created,
            // Apple Photos doesn't tell the time zone a photo was taken in.
            localOffsetHours: Double(TimeZone.autoupdatingCurrent.secondsFromGMT(for: created)) / 3600,
            isImage: !isVideo,
            ratio: photo.pixelWidth > 0 && photo.pixelHeight > 0
                ? Double(photo.pixelWidth) / Double(photo.pixelHeight) : 1,
            durationMs: isVideo ? Int(photo.duration * 1000) : nil,
            livePhotoVideoId: photo.mediaSubtypes.contains(.photoLive) ? id : nil,
            isFavorite: false, isTrashed: false,
            latitude: place?.latitude, longitude: place?.longitude)
    }
}

/// Tells when something changes in Apple Photos, such as a photo being taken.
nonisolated final class ApplePhotosChanges: NSObject, PHPhotoLibraryChangeObserver, Sendable {
    private let changed: @Sendable () -> Void

    init(changed: @escaping @Sendable () -> Void) {
        self.changed = changed
        super.init()
        PHPhotoLibrary.shared().register(self)
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) { changed() }

    func stop() { PHPhotoLibrary.shared().unregisterChangeObserver(self) }
}
