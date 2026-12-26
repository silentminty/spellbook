import Foundation
import CoreLocation

/// The app's lightweight asset model, built from timeline columns or full DTOs.
nonisolated struct Asset: Identifiable, Hashable, Sendable, Codable {
    let id: String
    /// UTC capture time.
    let fileCreatedAt: Date
    let localOffsetHours: Double
    var isImage: Bool
    var ratio: Double
    var durationMs: Int?
    var livePhotoVideoId: String?
    var isFavorite: Bool
    var isTrashed: Bool
    var thumbhash: String?
    var city: String?
    var country: String?
    var latitude: Double?
    var longitude: Double?
    var stackId: String?
    var stackCount: Int?
    var projectionType: String?
    var originalFileName: String?
    var mimeType: String?

    /// Wall-clock capture time (see `LocalClock`).
    var localDate: Date { LocalClock.local(fromUTC: fileCreatedAt, offsetHours: localOffsetHours) }
    var isVideo: Bool { !isImage }
    var isLivePhoto: Bool { isImage && livePhotoVideoId != nil }
    /// A 360° photo sphere (equirectangular projection); also counts as a panorama.
    var isPhotoSphere: Bool { projectionType?.uppercased() == "EQUIRECTANGULAR" }

    var isPanorama: Bool {
        if let p = projectionType, !p.isEmpty { return true }
        return ratio >= 2.3
    }
    var isRaw: Bool {
        guard let name = originalFileName?.lowercased() else { return false }
        return Self.rawExtensions.contains(where: { name.hasSuffix($0) })
    }
    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude, latitude != 0 || longitude != 0 else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    static let rawExtensions = [
        ".dng", ".cr2", ".cr3", ".nef", ".arw", ".raf", ".orf", ".rw2", ".pef", ".srw", ".3fr", ".iiq", ".raw",
    ]

    var typeLabel: String {
        if isVideo { return "Video" }
        if isLivePhoto { return "Live Photo" }
        if isRaw { return "RAW" }
        if isPanorama { return "Panorama" }
        return "Photo"
    }

    /// VoiceOver label: "Photo, Dec 8, Sintra" / "Video 0:42, Dec 8".
    var accessibilityLabel: String {
        var parts: [String] = []
        if isVideo, let d = durationMs {
            parts.append("Video \(LocalClock.duration(ms: d))")
        } else {
            parts.append(typeLabel)
        }
        parts.append(LocalClock.string(localDate, .dayMonthYear))
        if let city { parts.append(city) }
        if isFavorite { parts.append("Favorite") }
        if isOnlyOnPhone { parts.append("Not uploaded yet") }
        return parts.joined(separator: ", ")
    }
}

extension Asset {
    nonisolated init(dto: AssetDTO) {
        let offset = dto.localDateTime.timeIntervalSince(dto.fileCreatedAt) / 3600
        let w = Double(dto.exifInfo?.exifImageWidth ?? dto.width ?? 0)
        let h = Double(dto.exifInfo?.exifImageHeight ?? dto.height ?? 0)
        var ratio = (w > 0 && h > 0) ? w / h : 1
        if let o = dto.exifInfo?.orientation, ["5", "6", "7", "8"].contains(o), w > 0, h > 0 { ratio = h / w }
        self.init(
            id: dto.id,
            fileCreatedAt: dto.fileCreatedAt,
            localOffsetHours: (offset * 4).rounded() / 4,
            isImage: dto.type != .video,
            ratio: ratio,
            durationMs: dto.type == .video ? dto.durationMs : nil,
            livePhotoVideoId: dto.livePhotoVideoId,
            isFavorite: dto.isFavorite,
            isTrashed: dto.isTrashed,
            thumbhash: dto.thumbhash,
            city: dto.exifInfo?.city,
            country: dto.exifInfo?.country,
            latitude: dto.exifInfo?.latitude,
            longitude: dto.exifInfo?.longitude,
            stackId: dto.stack?.id,
            stackCount: dto.stack?.assetCount,
            projectionType: dto.exifInfo?.projectionType,
            originalFileName: dto.originalFileName,
            mimeType: dto.originalMimeType
        )
    }
}

/// Turns the columnar `/timeline/bucket` response into `[Asset]`.
nonisolated enum TimelineAdapter {
    static func assets(from c: TimeBucketAssetsDTO) -> [Asset] {
        let n = c.id.count
        var out: [Asset] = []
        out.reserveCapacity(n)
        func at<T>(_ a: [T?]?, _ i: Int) -> T? {
            guard let a, i < a.count else { return nil }
            return a[i]
        }
        for i in 0..<n {
            guard i < c.fileCreatedAt.count, let created = ImmichCoding.parseDate(c.fileCreatedAt[i]) else { continue }
            let stack = at(c.stack, i)
            let isImage = i < c.isImage.count ? c.isImage[i] : true
            out.append(
                Asset(
                    id: c.id[i],
                    fileCreatedAt: created,
                    localOffsetHours: i < c.localOffsetHours.count ? c.localOffsetHours[i] : 0,
                    isImage: isImage,
                    ratio: i < c.ratio.count && c.ratio[i] > 0 ? c.ratio[i] : 1,
                    durationMs: isImage ? nil : (i < c.duration.count ? c.duration[i] : nil),
                    livePhotoVideoId: i < c.livePhotoVideoId.count ? c.livePhotoVideoId[i] : nil,
                    isFavorite: i < c.isFavorite.count ? c.isFavorite[i] : false,
                    isTrashed: i < c.isTrashed.count ? c.isTrashed[i] : false,
                    thumbhash: i < c.thumbhash.count ? c.thumbhash[i] : nil,
                    city: at(c.city, i),
                    country: at(c.country, i),
                    latitude: at(c.latitude, i),
                    longitude: at(c.longitude, i),
                    stackId: stack?.first,
                    stackCount: stack.flatMap { $0.count > 1 ? Int($0[1]) : nil },
                    projectionType: at(c.projectionType, i)
                ))
        }
        return out
    }
}
