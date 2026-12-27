import Foundation
import CoreGraphics

// DTOs written by hand from the Immich v3.4.2 OpenAPI file
// (open-api/immich-openapi-specs.json at tag v3.4.2). Only the fields the
// app uses are declared; unknown keys are ignored by Codable.

// MARK: - Server

nonisolated struct ServerPingDTO: Codable, Sendable { let res: String }

nonisolated struct ServerVersionDTO: Codable, Sendable, Hashable {
    let major: Int
    let minor: Int
    let patch: Int
    var display: String { "v\(major).\(minor).\(patch)" }
}

/// `GET /server/features` (deprecated in 3.4.2 but still served).
nonisolated struct ServerFeaturesDTO: Codable, Sendable, Hashable {
    var facialRecognition: Bool = true
    var map: Bool = true
    var ocr: Bool = true
    var reverseGeocoding: Bool = true
    var search: Bool = true
    var smartSearch: Bool = true
    var trash: Bool = true

    static let all = ServerFeaturesDTO()

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        facialRecognition = (try? c.decode(Bool.self, forKey: .facialRecognition)) ?? true
        map = (try? c.decode(Bool.self, forKey: .map)) ?? true
        ocr = (try? c.decode(Bool.self, forKey: .ocr)) ?? true
        reverseGeocoding = (try? c.decode(Bool.self, forKey: .reverseGeocoding)) ?? true
        search = (try? c.decode(Bool.self, forKey: .search)) ?? true
        smartSearch = (try? c.decode(Bool.self, forKey: .smartSearch)) ?? true
        trash = (try? c.decode(Bool.self, forKey: .trash)) ?? true
    }
}

// MARK: - User

nonisolated struct UserDTO: Codable, Sendable, Hashable {
    let id: String
    let name: String
    let email: String
}

// MARK: - Timeline

nonisolated struct TimeBucketDTO: Codable, Sendable, Hashable {
    let timeBucket: String
    let count: Int
}

/// `GET /timeline/bucket` — columnar arrays (marked internal by Immich; only
/// `TimelineAdapter` reads this type).
nonisolated struct TimeBucketAssetsDTO: Codable, Sendable {
    let id: [String]
    let fileCreatedAt: [String]
    let localOffsetHours: [Double]
    let isImage: [Bool]
    let isFavorite: [Bool]
    let isTrashed: [Bool]
    let ratio: [Double]
    let duration: [Int?]
    let livePhotoVideoId: [String?]
    let thumbhash: [String?]
    let projectionType: [String?]?
    let city: [String?]?
    let country: [String?]?
    let latitude: [Double?]?
    let longitude: [Double?]?
    /// `[stackId, assetCount]` tuples, null for non-stacked assets.
    let stack: [[String]?]?
}

// MARK: - Assets

nonisolated enum AssetTypeDTO: String, Codable, Sendable {
    case image = "IMAGE", video = "VIDEO", audio = "AUDIO", other = "OTHER"
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = AssetTypeDTO(rawValue: raw.uppercased()) ?? .other
    }
}

nonisolated struct ExifDTO: Codable, Sendable, Hashable {
    var city: String?
    var country: String?
    var state: String?
    var dateTimeOriginal: Date?
    var description: String?
    var exifImageHeight: Int?
    var exifImageWidth: Int?
    var exposureTime: String?
    var fNumber: Double?
    var fileSizeInByte: Int?
    var focalLength: Double?
    var iso: Int?
    var latitude: Double?
    var longitude: Double?
    var lensModel: String?
    var make: String?
    var model: String?
    var orientation: String?
    var projectionType: String?
    var timeZone: String?
}

nonisolated struct AssetStackDTO: Codable, Sendable, Hashable {
    let id: String
    let assetCount: Int
    let primaryAssetId: String
}

nonisolated struct AssetDTO: Codable, Sendable, Hashable, Identifiable {
    let id: String
    let type: AssetTypeDTO
    let fileCreatedAt: Date
    let localDateTime: Date
    let originalFileName: String
    var originalMimeType: String?
    var isFavorite: Bool
    var isTrashed: Bool
    var livePhotoVideoId: String?
    /// Milliseconds. 3.4.2 sends an integer; older servers sent "H:MM:SS.ffffff".
    var durationMs: Int?
    var width: Int?
    var height: Int?
    var thumbhash: String?
    var exifInfo: ExifDTO?
    var people: [PersonDTO]?
    var stack: AssetStackDTO?
    /// Base64 SHA-1 of the original file; finds the phone's copy in Apple Photos.
    var checksum: String?
    var ownerId: String?

    enum CodingKeys: String, CodingKey {
        case id, type, fileCreatedAt, localDateTime, originalFileName, originalMimeType, isFavorite, isTrashed
        case livePhotoVideoId, durationMs = "duration", width, height, thumbhash, exifInfo, people, stack, checksum
        case ownerId
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        type = try c.decode(AssetTypeDTO.self, forKey: .type)
        fileCreatedAt = try c.decode(Date.self, forKey: .fileCreatedAt)
        localDateTime = (try? c.decode(Date.self, forKey: .localDateTime)) ?? fileCreatedAt
        originalFileName = (try? c.decode(String.self, forKey: .originalFileName)) ?? ""
        originalMimeType = try? c.decodeIfPresent(String.self, forKey: .originalMimeType)
        isFavorite = (try? c.decode(Bool.self, forKey: .isFavorite)) ?? false
        isTrashed = (try? c.decode(Bool.self, forKey: .isTrashed)) ?? false
        livePhotoVideoId = try? c.decodeIfPresent(String.self, forKey: .livePhotoVideoId)
        if let ms = try? c.decodeIfPresent(Int.self, forKey: .durationMs) {
            durationMs = ms
        } else if let s = try? c.decodeIfPresent(String.self, forKey: .durationMs) {
            durationMs = DurationParser.milliseconds(fromClock: s)
        }
        width = try? c.decodeIfPresent(Int.self, forKey: .width)
        height = try? c.decodeIfPresent(Int.self, forKey: .height)
        thumbhash = try? c.decodeIfPresent(String.self, forKey: .thumbhash)
        exifInfo = try? c.decodeIfPresent(ExifDTO.self, forKey: .exifInfo)
        people = try? c.decodeIfPresent([PersonDTO].self, forKey: .people)
        stack = try? c.decodeIfPresent(AssetStackDTO.self, forKey: .stack)
        checksum = try? c.decodeIfPresent(String.self, forKey: .checksum)
        ownerId = try? c.decodeIfPresent(String.self, forKey: .ownerId)
    }
}

nonisolated enum DurationParser {
    /// "0:00:42.000000" → 42000. Returns nil for zero/empty durations.
    static func milliseconds(fromClock s: String) -> Int? {
        let parts = s.split(separator: ":")
        guard parts.count == 3, let h = Double(parts[0]), let m = Double(parts[1]), let sec = Double(parts[2]) else {
            return nil
        }
        let ms = Int(((h * 3600) + (m * 60) + sec) * 1000)
        return ms > 0 ? ms : nil
    }
}

nonisolated struct StackDTO: Codable, Sendable {
    let id: String
    let primaryAssetId: String
    let assets: [AssetDTO]
}

nonisolated struct AssetBulkDeleteBody: Codable, Sendable { let ids: [String]; let force: Bool }
nonisolated struct AssetBulkFavoriteBody: Codable, Sendable { let ids: [String]; let isFavorite: Bool }
nonisolated struct BulkIdsBody: Codable, Sendable { let ids: [String] }
nonisolated struct TrashResponseDTO: Codable, Sendable { let count: Int }

// MARK: - Faces & people

nonisolated struct PersonDTO: Codable, Sendable, Hashable, Identifiable {
    let id: String
    var name: String
    /// "yyyy-MM-dd" or null.
    var birthDate: String?
    var thumbnailPath: String?
    var isHidden: Bool?
    var isFavorite: Bool?
    var updatedAt: Date?
    /// Some asset responses embed faces. Immich 3.4.2 supplies them separately via /faces.
    var faces: [FaceDTO]?
}

nonisolated struct PeopleResponseDTO: Codable, Sendable {
    let people: [PersonDTO]
    let total: Int
    var hasNextPage: Bool?
}

nonisolated struct PersonStatisticsDTO: Codable, Sendable { let assets: Int }

nonisolated struct FaceDTO: Codable, Sendable, Hashable, Identifiable {
    let id: String
    let boundingBoxX1: Int
    let boundingBoxX2: Int
    let boundingBoxY1: Int
    let boundingBoxY2: Int
    let imageWidth: Int
    let imageHeight: Int
    var person: PersonDTO?

    /// Face box in unit coordinates (0…1) of the image the face was detected on.
    var unitRect: CGRect {
        let w = max(1, Double(imageWidth)), h = max(1, Double(imageHeight))
        return CGRect(
            x: Double(boundingBoxX1) / w, y: Double(boundingBoxY1) / h,
            width: Double(boundingBoxX2 - boundingBoxX1) / w,
            height: Double(boundingBoxY2 - boundingBoxY1) / h)
    }
}

// MARK: - Search

/// v3.2+ search filter shape (`SearchFilter` in the 3.4.2 spec).
nonisolated struct SearchFilterDTO: Codable, Sendable, Hashable {
    nonisolated struct IdsFilter: Codable, Sendable, Hashable { var all: [String]?; var any: [String]? }
    nonisolated struct StringFilter: Codable, Sendable, Hashable { var eq: String?; var `in`: [String]? }
    nonisolated struct PatternFilter: Codable, Sendable, Hashable { var like: String? }
    nonisolated struct SimilarityFilter: Codable, Sendable, Hashable { var matches: String }
    nonisolated struct DateFilter: Codable, Sendable, Hashable { var gte: Date?; var lt: Date? }
    nonisolated struct TypeFilter: Codable, Sendable, Hashable { var eq: String? }
    nonisolated struct BoolFilter: Codable, Sendable, Hashable { var eq: Bool }
    nonisolated struct VisibilityFilter: Codable, Sendable, Hashable { var `in`: [String]? }
    /// `{"ne": null}`: the field has a value.
    nonisolated struct HasValueFilter: Codable, Sendable, Hashable {
        private enum CodingKeys: String, CodingKey { case ne }
        init() {}
        init(from decoder: Decoder) throws {}
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeNil(forKey: .ne)
        }
    }

    var personIds: IdsFilter?
    var city: StringFilter?
    var state: StringFilter?
    var country: StringFilter?
    var takenAt: DateFilter?
    var createdAt: DateFilter?
    var type: TypeFilter?
    var originalFileName: PatternFilter?
    var description: PatternFilter?
    var ocr: SimilarityFilter?
    var isMotion: BoolFilter?
    var visibility: VisibilityFilter?
    var make: HasValueFilter?
    var checksum: StringFilter?
    /// A photo must match at least one of these, and everything else in the filter. Each needs a condition of its own.
    var or: [SearchFilterDTO]?

    var isEmpty: Bool {
        personIds == nil && city == nil && state == nil && country == nil && takenAt == nil && createdAt == nil
            && type == nil
            && originalFileName == nil && description == nil && ocr == nil && isMotion == nil && make == nil
            && checksum == nil && or == nil
    }
}

nonisolated struct SearchOrderDTO: Codable, Sendable, Hashable {
    var field: String = "localDateTime"  // fileCreatedAt | localDateTime | fileSizeInBytes | rating
    var direction: String = "asc"  // asc | desc
}

/// `POST /search/smart`. In 3.4.2 the new (filter) shape has no cursor; `size` ≤ 1000.
nonisolated struct SmartSearchBody: Codable, Sendable {
    /// Words, or else `queryAssetId`: the server needs one of them, and takes the words when it gets both.
    var query: String?
    /// The photo to find others like.
    var queryAssetId: String?
    var size: Int = 100
    var filter: SearchFilterDTO?
    var withExif: Bool = true
}

/// `POST /search/metadata` with cursor paging.
nonisolated struct MetadataSearchBody: Codable, Sendable {
    var filter: SearchFilterDTO
    var size: Int = 250
    var cursor: String?
    var orderBy: SearchOrderDTO?
    var withExif: Bool = true
    var withPeople: Bool = false
}

nonisolated struct SearchAssetsPageDTO: Codable, Sendable {
    let items: [AssetDTO]
    var nextCursor: String?
    var total: Int?
    var count: Int?
}

nonisolated struct SearchResponseDTO: Codable, Sendable { let assets: SearchAssetsPageDTO }

// MARK: - Map

nonisolated struct MapMarkerDTO: Codable, Sendable, Hashable, Identifiable {
    let id: String
    let lat: Double
    let lon: Double
    var city: String?
    var country: String?
    var state: String?
}

nonisolated struct ReverseGeocodeDTO: Codable, Sendable, Hashable {
    var city: String?
    var country: String?
    var state: String?
}

// MARK: - Coding

nonisolated enum ImmichCoding {
    static let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    static let plain = Date.ISO8601FormatStyle()

    static func parseDate(_ s: String) -> Date? {
        if let d = try? fractional.parse(s) { return d }
        if let d = try? plain.parse(s) { return d }
        if s.count == 10 { return parseDay(s) }
        // "2024-03-14T10:22:11" without zone → treat as UTC
        if let d = try? plain.parse(s + "Z") { return d }
        return nil
    }

    /// "yyyy-MM-dd" at 00:00 UTC.
    static func parseDay(_ s: String) -> Date? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return LocalClock.calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            let c = try dec.singleValueContainer()
            let s = try c.decode(String.self)
            guard let date = parseDate(s) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Bad date \(s)")
            }
            return date
        }
        return d
    }

    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, enc in
            var c = enc.singleValueContainer()
            try c.encode(fractional.format(date))
        }
        return e
    }
}
