import Foundation
import ImageIO
import UniformTypeIdentifiers
import os

/// Answers the requests of `ImmichClient` from the photos in the app, in the shapes of Immich 3.4.2, so every page runs
/// its normal code without a server. Favorites and Trash work, but only in memory: a new one starts fresh.
nonisolated final class SampleServer: Sendable {
    private struct Photo: Sendable {
        let item: SampleLibrary.Item
        let place: SampleLibrary.Place?
        let local: Date
        let taken: Date
        var isFavorite: Bool
        var isTrashed = false

        var id: String { item.id }
        var isVideo: Bool { item.video != nil }
        var month: String { ImmichCoding.fractional.format(local).prefix(7) + "-01T00:00:00.000Z" }
        var clipID: String? { item.live == true ? item.id + "-live" : nil }
    }

    /// The day the dates were set for (`LocalClock.dayKey`).
    let day: Int
    private let people: [String]
    private let places: [SampleLibrary.Place]
    /// Newest first.
    private let photos: OSAllocatedUnfairLock<[Photo]>

    /// `now` by the clock on the wall.
    init(now: Date = SampleServer.wallClock()) {
        let library = SampleLibrary()
        day = LocalClock.dayKey(now)
        people = library.people
        places = library.places.values.sorted { $0.city < $1.city }
        let all = library.items.map { item in
            let place = item.place.flatMap { library.places[$0] }
            let local = SampleLibrary.localDate(of: item, now: now)
            return Photo(
                item: item, place: place, local: local,
                taken: local.addingTimeInterval(-(place?.offset ?? Self.homeOffset) * 3600),
                isFavorite: item.favorite == true)
        }
        photos = OSAllocatedUnfairLock(initialState: all.sorted { $0.local > $1.local })
    }

    /// Hours from GMT for photos without a place.
    private static let homeOffset = -5.0

    static func wallClock(_ date: Date = Date(), in zone: TimeZone = .current) -> Date {
        date.addingTimeInterval(TimeInterval(zone.secondsFromGMT(for: date)))
    }

    // MARK: Requests

    private struct Answer {
        var status = 200
        var data = Data()
        var type = "application/json"
        var fileName: String?

        static func json(_ object: Any) -> Answer {
            Answer(data: (try? JSONSerialization.data(withJSONObject: object)) ?? Data())
        }
        static let done = Answer(status: 204)
        static func failed(_ status: Int, _ message: String) -> Answer {
            var answer = json(["message": message])
            answer.status = status
            return answer
        }
    }

    @concurrent func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try Task.checkCancellation()
        guard let url = request.url else { throw URLError(.badURL) }
        let answer = answer(request, url)
        var headers = ["Content-Type": answer.type]
        if let name = answer.fileName { headers["Content-Disposition"] = "attachment; filename=\"\(name)\"" }
        guard
            let response = HTTPURLResponse(
                url: url, statusCode: answer.status, httpVersion: nil, headerFields: headers)
        else { throw URLError(.badServerResponse) }
        return (answer.data, response)
    }

    private func answer(_ request: URLRequest, _ url: URL) -> Answer {
        let path = url.pathComponents.filter { $0 != "/" && $0 != "api" }
        let query = Dictionary(
            (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map {
                ($0.name, $0.value ?? "")
            },
            uniquingKeysWith: { first, _ in first })
        let body = request.httpBody ?? Data()
        switch (request.httpMethod ?? "GET", path.first, path.dropFirst().first, path.count) {
        case ("GET", "server", "ping", 2): return .json(["res": "pong"])
        case ("GET", "server", "version", 2): return .json(["major": 3, "minor": 4, "patch": 2])
        case ("GET", "server", "features", 2): return .json([String: Bool]())
        case ("GET", "users", "me", 2):
            let user = SampleLibrary.user
            return .json(["id": user.id, "name": user.name, "email": user.email])
        case ("GET", "timeline", "buckets", 2): return months(query)
        case ("GET", "timeline", "bucket", 2): return month(query)
        case ("PUT", "assets", nil, 1): return favorite(body)
        case ("DELETE", "assets", nil, 1): return delete(body)
        case ("GET", "assets", let id?, 2):
            return photo(id).map { .json(asset($0, withPeople: true)) } ?? .failed(400, "Not found")
        case ("GET", "assets", let id?, 3...): return media(id, path[2], size: query["size"])
        case ("GET", "stacks", let id?, 2): return stack(id)
        case ("GET", "faces", nil, 1): return .json(photo(query["id"] ?? "").map(faces) ?? [])
        case ("GET", "people", nil, 1):
            return .json(["people": people.map(person), "total": people.count, "hasNextPage": false])
        case ("GET", "people", let id?, 3): return path[2] == "statistics" ? statistics(id) : portrait(id)
        case ("POST", "trash", let action?, _): return trash(action, one: path.count == 3, body)
        case ("POST", "search", "smart", 2): return smartSearch(body)
        case ("POST", "search", "metadata", 2): return search(body)
        case ("GET", "search", "suggestions", 2): return suggestions(query)
        case ("GET", "map", "markers", 2): return markers(query)
        case ("GET", "map", "reverse-geocode", 2): return nearestPlace(query)
        default: return .failed(404, "The sample photos have no \(url.path())")
        }
    }

    private func photo(_ id: String) -> Photo? { photos.withLock { $0.first { $0.id == id } } }

    /// Newest first. Photos under another one in a stack are left out, as in Immich's timeline.
    private func shown(trashed: Bool = false) -> [Photo] {
        photos.withLock { $0.filter { $0.isTrashed == trashed && (trashed || $0.item.stackedOn == nil) } }
    }

    // MARK: Timeline

    private func months(_ query: [String: String]) -> Answer {
        var shown = shown(trashed: query["isTrashed"] == "true")
        if let person = query["personId"] { shown = shown.filter { personID(of: $0) == person } }
        let counts = Dictionary(grouping: shown, by: \.month).mapValues(\.count)
        return .json(
            counts.sorted { $0.key > $1.key }.map { ["timeBucket": $0.key, "count": $0.value] as [String: Any] })
    }

    private func month(_ query: [String: String]) -> Answer {
        let photos = shown(trashed: query["isTrashed"] == "true").filter { $0.month == query["timeBucket"] }
        func column(_ value: (Photo) -> Any?) -> [Any] { photos.map { value($0) ?? NSNull() } }
        return .json([
            "id": column(\.id),
            "fileCreatedAt": column { ImmichCoding.fractional.format($0.taken) },
            "localOffsetHours": column { $0.place?.offset ?? Self.homeOffset },
            "isImage": column { !$0.isVideo },
            "isFavorite": column(\.isFavorite),
            "isTrashed": column(\.isTrashed),
            "ratio": column { Double($0.item.width) / Double($0.item.height) },
            "duration": column(\.item.video),
            "livePhotoVideoId": column(\.clipID),
            "thumbhash": column(\.item.thumbhash),
            "projectionType": column { _ in nil },
            "city": column { $0.place?.city },
            "country": column { $0.place?.country },
            "latitude": column { $0.place?.lat },
            "longitude": column { $0.place?.lon },
            "stack": column { photo in self.stackSize(photo).map { [photo.id, String($0)] } },
        ])
    }

    // MARK: Photos

    private func stackSize(_ photo: Photo) -> Int? {
        let under = photos.withLock { $0.count { $0.item.stackedOn == photo.id && !$0.isTrashed } }
        return under > 0 ? under + 1 : nil
    }

    private func stack(_ id: String) -> Answer {
        let photos = photos.withLock { $0.filter { ($0.id == id || $0.item.stackedOn == id) && !$0.isTrashed } }
        guard photos.count > 1 else { return .failed(400, "Not found") }
        let ordered = photos.filter { $0.id == id } + photos.filter { $0.id != id }
        return .json(["id": id, "primaryAssetId": id, "assets": ordered.map { asset($0) }])
    }

    private func asset(_ photo: Photo, withPeople: Bool = false) -> [String: Any] {
        let type = photo.isVideo ? "mp4" : "heic"
        var exif: [String: Any] = [
            "make": "SpellBook", "model": "Sample photo", "description": photo.item.title,
            "exifImageWidth": photo.item.width, "exifImageHeight": photo.item.height,
        ]
        if let place = photo.place {
            exif["city"] = place.city
            exif["state"] = place.state
            exif["country"] = place.country
            exif["latitude"] = place.lat
            exif["longitude"] = place.lon
        }
        let file = photo.isVideo ? SampleLibrary.clipFile(photo.id) : SampleLibrary.photoFile(photo.id)
        exif["fileSizeInByte"] = try? file?.resourceValues(forKeys: [.fileSizeKey]).fileSize
        var asset: [String: Any] = [
            "id": photo.id, "type": photo.isVideo ? "VIDEO" : "IMAGE",
            "fileCreatedAt": ImmichCoding.fractional.format(photo.taken),
            "localDateTime": ImmichCoding.fractional.format(photo.local),
            "originalFileName": "\(photo.id).\(type)", "originalMimeType": photo.isVideo ? "video/mp4" : "image/heic",
            "isFavorite": photo.isFavorite, "isTrashed": photo.isTrashed,
            "width": photo.item.width, "height": photo.item.height, "thumbhash": photo.item.thumbhash,
            "ownerId": SampleLibrary.user.id, "exifInfo": exif,
        ]
        asset["duration"] = photo.item.video
        asset["livePhotoVideoId"] = photo.clipID
        if let count = stackSize(photo) {
            asset["stack"] = ["id": photo.id, "assetCount": count, "primaryAssetId": photo.id] as [String: Any]
        }
        if withPeople { asset["people"] = photo.item.person.map { [person($0)] } ?? [] }
        return asset
    }

    private func media(_ id: String, _ kind: String, size: String?) -> Answer {
        if kind == "video" { return file(SampleLibrary.clipFile(id), type: "video/mp4", name: id + ".mp4") }
        guard let photo = photo(id) else { return .failed(404, "Not found") }
        if kind == "original" {
            return photo.isVideo
                ? file(SampleLibrary.clipFile(id), type: "video/mp4", name: id + ".mp4")
                : file(SampleLibrary.photoFile(id), type: "image/heic", name: id + ".heic")
        }
        guard size == nil || size == "thumbnail" else {
            return file(SampleLibrary.photoFile(id), type: "image/heic", name: id + ".heic")
        }
        return picture(id, maxPixel: 500)
    }

    private func file(_ url: URL?, type: String, name: String) -> Answer {
        guard let url, let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            return .failed(404, "Not found")
        }
        return Answer(data: data, type: type, fileName: name)
    }

    /// A smaller JPEG of a photo, or of the part around `face`.
    private func picture(_ id: String, maxPixel: Int, face: [Double]? = nil) -> Answer {
        guard let url = SampleLibrary.photoFile(id), let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            var image = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                ] as CFDictionary)
        else { return .failed(404, "Not found") }
        if let face, face.count == 4 {
            let width = Double(image.width), height = Double(image.height)
            let side = min(max((face[2] - face[0]) * width, (face[3] - face[1]) * height) * 1.3, width, height)
            let x = min(max((face[0] + face[2]) / 2 * width - side / 2, 0), width - side)
            let y = min(max((face[1] + face[3]) / 2 * height - side / 2, 0), height - side)
            image = image.cropping(to: CGRect(x: x, y: y, width: side, height: side)) ?? image
        }
        let data = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            return .failed(500, "Can't make a picture")
        }
        CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(output) else { return .failed(500, "Can't make a picture") }
        return Answer(data: data as Data, type: "image/jpeg")
    }

    // MARK: Changes

    private func change(_ ids: [String]?, _ edit: @Sendable (inout Photo) -> Bool) -> Int {
        let ids = ids.map(Set.init)
        return photos.withLock { photos in
            var changed = 0
            for index in photos.indices where ids?.contains(photos[index].id) ?? true {
                if edit(&photos[index]) { changed += 1 }
            }
            return changed
        }
    }

    private func favorite(_ body: Data) -> Answer {
        guard let body = decode(AssetBulkFavoriteBody.self, body) else { return .failed(400, "Bad request") }
        _ = change(body.ids) {
            $0.isFavorite = body.isFavorite; return true
        }
        return .done
    }

    private func delete(_ body: Data) -> Answer {
        guard let body = decode(AssetBulkDeleteBody.self, body) else { return .failed(400, "Bad request") }
        if body.force {
            let ids = Set(body.ids)
            photos.withLock { $0.removeAll { ids.contains($0.id) } }
        } else {
            _ = change(body.ids) {
                $0.isTrashed = true; return true
            }
        }
        return .done
    }

    private func trash(_ action: String, one: Bool, _ body: Data) -> Answer {
        switch action {
        case "restore":
            let ids = one ? decode(BulkIdsBody.self, body)?.ids ?? [] : nil
            let count = change(ids) { photo in
                defer { photo.isTrashed = false }
                return photo.isTrashed
            }
            return .json(["count": count])
        case "empty":
            let count = photos.withLock { photos in
                let before = photos.count
                photos.removeAll(where: \.isTrashed)
                return before - photos.count
            }
            return .json(["count": count])
        default: return .failed(404, "Not found")
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) -> T? {
        try? ImmichCoding.decoder().decode(type, from: data)
    }

    // MARK: People

    private func personID(_ name: String) -> String { "sample-" + name.lowercased() }
    private func personID(of photo: Photo) -> String? { photo.item.person.map(personID) }

    private func person(_ name: String) -> [String: Any] {
        ["id": personID(name), "name": name, "isHidden": false, "isFavorite": false]
    }

    private func faces(_ photo: Photo) -> [[String: Any]] {
        guard let name = photo.item.person, let box = photo.item.face, box.count == 4 else { return [] }
        let width = Double(photo.item.width), height = Double(photo.item.height)
        return [
            [
                "id": "face-" + photo.id, "person": person(name),
                "boundingBoxX1": Int(box[0] * width), "boundingBoxY1": Int(box[1] * height),
                "boundingBoxX2": Int(box[2] * width), "boundingBoxY2": Int(box[3] * height),
                "imageWidth": photo.item.width, "imageHeight": photo.item.height,
            ]
        ]
    }

    private func statistics(_ id: String) -> Answer {
        .json(["assets": shown().count { personID(of: $0) == id }])
    }

    private func portrait(_ id: String) -> Answer {
        guard let photo = photos.withLock({ $0.first { $0.item.person.map(self.personID) == id } }) else {
            return .failed(404, "Not found")
        }
        return picture(photo.id, maxPixel: 1600, face: photo.item.face)
    }

    // MARK: Search

    private func page(_ photos: [Photo], total: Int, next: String? = nil, withPeople: Bool = false) -> Answer {
        var page: [String: Any] = [
            "items": photos.map { asset($0, withPeople: withPeople) }, "total": total, "count": photos.count,
        ]
        page["nextCursor"] = next
        return .json(["assets": page])
    }

    private func search(_ body: Data) -> Answer {
        guard let body = decode(MetadataSearchBody.self, body) else { return .failed(400, "Bad request") }
        var found = shown().filter { matches($0, body.filter) }
        if body.orderBy?.direction == "asc" { found.reverse() }
        let start = min(max(body.cursor.flatMap(Int.init) ?? 0, 0), found.count)
        let end = min(start + max(body.size, 1), found.count)
        return page(
            Array(found[start..<end]), total: found.count, next: end < found.count ? String(end) : nil,
            withPeople: body.withPeople)
    }

    /// Goes by the words that come with each photo; a real server compares pictures.
    private func smartSearch(_ body: Data) -> Answer {
        guard let body = decode(SmartSearchBody.self, body) else { return .failed(400, "Bad request") }
        let pool = shown().filter { photo in body.filter.map { matches(photo, $0) } ?? true }
        let wanted: Set<String>
        var first: [Photo] = []
        if let query = body.query, !query.isEmpty {
            wanted = Set(Self.words(query))
        } else if let photo = body.queryAssetId.flatMap(photo) {
            wanted = words(of: photo)
            first = pool.filter { $0.id == photo.id }
        } else {
            return .failed(400, "Either `query` or `queryAssetId` must be set")
        }
        let ranked = pool.map { (photo: $0, score: words(of: $0).intersection(wanted).count) }
            .filter { item in item.score > 0 && !first.contains { $0.id == item.photo.id } }
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.photo.local > $1.photo.local }
        let found = Array((first + ranked.map(\.photo)).prefix(max(body.size, 1)))
        return page(found, total: found.count)
    }

    private func words(of photo: Photo) -> Set<String> {
        let place = photo.place.map { [$0.city, $0.state] } ?? []
        let text = photo.item.words + place + [photo.item.person ?? ""]
        return Set(text.flatMap(Self.words))
    }

    private static let fillers: Set<String> = ["a", "an", "and", "at", "from", "in", "my", "of", "on", "the", "with"]

    /// Lowercase words, without fillers and with a plural s taken off.
    static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
            .filter { !fillers.contains($0) }
            .map { $0.count > 3 && $0.hasSuffix("s") && !$0.hasSuffix("ss") ? String($0.dropLast()) : $0 }
    }

    private func matches(_ photo: Photo, _ filter: SearchFilterDTO) -> Bool {
        func fits(_ value: String?, _ wanted: SearchFilterDTO.StringFilter?) -> Bool {
            guard let wanted else { return true }
            if let equal = wanted.eq, value != equal { return false }
            if let any = wanted.in, !(value.map(any.contains) ?? false) { return false }
            return true
        }
        func fits(_ date: Date, _ range: SearchFilterDTO.DateFilter?) -> Bool {
            if let start = range?.gte, date < start { return false }
            if let end = range?.lt, date >= end { return false }
            return true
        }
        let person = personID(of: photo)
        if let all = filter.personIds?.all, !all.allSatisfy({ $0 == person }) { return false }
        if let any = filter.personIds?.any, !any.contains(where: { $0 == person }) { return false }
        guard fits(photo.place?.city, filter.city), fits(photo.place?.state, filter.state),
            fits(photo.place?.country, filter.country), fits(photo.taken, filter.takenAt),
            // They were all added at once, long ago.
            fits(.distantPast, filter.createdAt),
            // None has a checksum, so none is taken for a photo on this phone.
            filter.checksum == nil, filter.ocr == nil
        else { return false }
        if let type = filter.type?.eq, type != (photo.isVideo ? "VIDEO" : "IMAGE") { return false }
        if let motion = filter.isMotion?.eq, motion != (photo.clipID != nil) { return false }
        if let name = filter.originalFileName?.like, !photo.id.localizedCaseInsensitiveContains(name) { return false }
        if let text = filter.description?.like, !photo.item.title.localizedCaseInsensitiveContains(text) {
            return false
        }
        if let or = filter.or, !or.contains(where: { matches(photo, $0) }) { return false }
        return true
    }

    private func suggestions(_ query: [String: String]) -> Answer {
        let places = shown().compactMap(\.place).filter { query["state"] == nil || $0.state == query["state"] }
        let values: [String] =
            switch query["type"] {
            case "city": places.map(\.city)
            case "state": places.map(\.state)
            case "country": places.map(\.country)
            default: []
            }
        return .json(Set(values).sorted())
    }

    // MARK: Map

    private func markers(_ query: [String: String]) -> Answer {
        let range = SearchFilterDTO(
            takenAt: .init(
                gte: query["fileCreatedAfter"].flatMap(ImmichCoding.parseDate),
                lt: query["fileCreatedBefore"].flatMap(ImmichCoding.parseDate)))
        return .json(
            shown().filter { matches($0, range) }.compactMap { photo in
                photo.place.map {
                    [
                        "id": photo.id, "lat": $0.lat, "lon": $0.lon, "city": $0.city, "state": $0.state,
                        "country": $0.country,
                    ]
                        as [String: Any]
                }
            })
    }

    private func nearestPlace(_ query: [String: String]) -> Answer {
        guard let lat = query["lat"].flatMap(Double.init), let lon = query["lon"].flatMap(Double.init) else {
            return .failed(400, "Bad request")
        }
        func distance(_ place: SampleLibrary.Place) -> Double {
            pow(place.lat - lat, 2) + pow((place.lon - lon) * cos(lat * .pi / 180), 2)
        }
        guard let place = places.min(by: { distance($0) < distance($1) }) else { return .json([Any]()) }
        return .json([["city": place.city, "state": place.state, "country": place.country]])
    }
}
