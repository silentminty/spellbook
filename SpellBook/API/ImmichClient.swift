import Foundation

nonisolated enum ImmichError: LocalizedError, Sendable, Equatable {
    case invalidURL
    case unauthorized
    case forbidden(String?)
    case http(Int, String?)
    case unreachable(String)
    case tls(host: String, fingerprint: String?, subject: String?)
    case offline
    case decoding(String)
    case canceled

    var errorDescription: String? {
        switch self {
        case .invalidURL: "That doesn't look like a server address."
        case .unauthorized: "The API key was rejected (401). Check it and try again."
        case .forbidden(let m): m ?? "The API key is missing a permission this needs."
        case .http(let code, let m): m.map { "Server error \(code): \($0)" } ?? "Server error \(code)."
        case .unreachable(let m): "Can't reach the server. \(m)"
        case .tls: "The server's certificate isn't trusted."
        case .offline: "You're offline."
        case .decoding(let m): "Unexpected response from the server. \(m)"
        case .canceled: "Canceled."
        }
    }
}

/// One client per signed-in server. All requests carry `x-api-key`.
actor ImmichClient {
    nonisolated let server: URL
    nonisolated let apiKey: String
    nonisolated let session: URLSession
    /// Set while the sample photos are open: it answers instead of the network.
    nonisolated let samples: SampleServer?
    private let decoder = ImmichCoding.decoder()
    private let encoder = ImmichCoding.encoder()

    /// Called on a 401 from any request (to send the user back to Connect).
    private var onUnauthorized: (@Sendable () -> Void)?

    init(server: URL, apiKey: String, trust: TrustStore = .shared) {
        self.server = server
        self.apiKey = apiKey
        samples = server == SampleLibrary.server ? SampleServer() : nil
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 8
        config.timeoutIntervalForRequest = 30
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config, delegate: TrustDelegate(store: trust), delegateQueue: nil)
    }

    func setUnauthorizedHandler(_ h: @escaping @Sendable () -> Void) { onUnauthorized = h }

    // MARK: URL building

    /// Normalizes user input ("photos.lan:2283", "https://x/api/") to a base URL without `/api`.
    nonisolated static func normalize(_ input: String, defaultScheme: String = "https") -> URL? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.contains("://") { s = "\(defaultScheme)://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        if s.lowercased().hasSuffix("/api") { s.removeLast(4) }
        guard let url = URL(string: s), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
            let host = url.host(), !host.isEmpty
        else { return nil }
        return url
    }

    nonisolated func url(_ path: String, query: [URLQueryItem] = []) -> URL {
        var c = URLComponents(url: server.appending(path: "api" + path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { c.queryItems = query }
        return c.url!
    }

    nonisolated func request(_ path: String, query: [URLQueryItem] = [], method: String = "GET") -> URLRequest {
        var r = URLRequest(url: url(path, query: query))
        r.httpMethod = method
        r.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        return r
    }

    nonisolated var authHeaders: [String: String] { ["x-api-key": apiKey] }

    // MARK: Core

    func get<T: Decodable & Sendable>(_ path: String, query: [URLQueryItem] = [], as: T.Type = T.self) async throws -> T
    {
        let data = try await perform(request(path, query: query))
        return try decode(data)
    }

    func send<T: Decodable & Sendable, B: Encodable & Sendable>(
        _ method: String, _ path: String, body: B, as: T.Type = T.self
    ) async throws -> T {
        var r = request(path, method: method)
        r.httpBody = try encoder.encode(body)
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let data = try await perform(r)
        return try decode(data)
    }

    func sendNoContent<B: Encodable & Sendable>(_ method: String, _ path: String, body: B?) async throws {
        var r = request(path, method: method)
        if let body {
            r.httpBody = try encoder.encode(body)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        _ = try await perform(r)
    }

    /// Raw bytes (thumbnails, originals). Not decoded here.
    func data(_ path: String, query: [URLQueryItem] = []) async throws -> Data {
        var r = request(path, query: query)
        r.setValue("image/*,*/*", forHTTPHeaderField: "Accept")
        return try await perform(r)
    }

    /// Downloads to a uniquely named temp file; returns it with the server's suggested name.
    func download(
        _ path: String, query: [URLQueryItem] = [], allowsMeteredAccess: Bool = true,
        allowsConstrainedAccess: Bool = true,
        fileName: String? = nil
    ) async throws -> (url: URL, name: String?) {
        var r = request(path, query: query)
        if !allowsMeteredAccess {
            r.allowsCellularAccess = false
            r.allowsExpensiveNetworkAccess = false
        }
        if !allowsConstrainedAccess { r.allowsConstrainedNetworkAccess = false }
        do {
            if let samples {
                let (data, response) = try await samples.data(for: r)
                try check(response, data: data)
                let dest = FileManager.default.temporaryDirectory.appending(path: fileName ?? UUID().uuidString)
                try data.write(to: dest)
                return (dest, response.suggestedFilename)
            }
            let (tmp, response) = try await session.download(for: r)
            defer { try? FileManager.default.removeItem(at: tmp) }
            try check(response, data: nil)
            let dest = FileManager.default.temporaryDirectory.appending(path: fileName ?? UUID().uuidString)
            try FileManager.default.moveItem(at: tmp, to: dest)
            return (dest, response.suggestedFilename)
        } catch {
            throw map(error, host: r.url?.host())
        }
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do { return try decoder.decode(T.self, from: data) } catch {
            throw ImmichError.decoding(String(describing: error).prefix(300).description)
        }
    }

    /// The answer of the server, or of the sample photos.
    func load(_ r: URLRequest) async throws -> (Data, URLResponse) {
        if let samples { return try await samples.data(for: r) }
        return try await session.data(for: r)
    }

    private func perform(_ r: URLRequest) async throws -> Data {
        do {
            let (data, response) = try await load(r)
            try check(response, data: data)
            return data
        } catch {
            throw map(error, host: r.url?.host())
        }
    }

    private func check(_ response: URLResponse, data: Data?) throws {
        guard let http = response as? HTTPURLResponse else { return }
        switch http.statusCode {
        case 200..<300: return
        case 401:
            onUnauthorized?()
            throw ImmichError.unauthorized
        case 403: throw ImmichError.forbidden(Self.message(data))
        default: throw ImmichError.http(http.statusCode, Self.message(data))
        }
    }

    private static func message(_ data: Data?) -> String? {
        guard let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let m = obj["message"] as? String { return m }
        if let m = obj["message"] as? [String] { return m.joined(separator: ", ") }
        return nil
    }

    nonisolated func map(_ error: Error, host: String?) -> Error {
        if error is ImmichError { return error }
        if error is CancellationError { return ImmichError.canceled }
        guard let u = error as? URLError else { return error }
        switch u.code {
        case .cancelled: return ImmichError.canceled
        case .notConnectedToInternet, .dataNotAllowed: return ImmichError.offline
        case .serverCertificateUntrusted, .serverCertificateHasUnknownRoot, .serverCertificateHasBadDate,
            .serverCertificateNotYetValid, .secureConnectionFailed, .clientCertificateRejected:
            let p = host.flatMap { TrustStore.shared.lastPresented(host: $0) }
            return ImmichError.tls(host: host ?? "", fingerprint: p?.fingerprint, subject: p?.subject)
        case .appTransportSecurityRequiresSecureConnection:
            return ImmichError.unreachable("Plain HTTP is only allowed for local network servers.")
        default:
            return ImmichError.unreachable(u.localizedDescription)
        }
    }
}

// MARK: - Endpoints (Immich 3.4.2)

extension ImmichClient {
    // Server
    func ping() async throws -> Bool { (try await get("/server/ping", as: ServerPingDTO.self)).res == "pong" }
    func version() async throws -> ServerVersionDTO { try await get("/server/version") }
    func features() async throws -> ServerFeaturesDTO { try await get("/server/features") }
    func me() async throws -> UserDTO { try await get("/users/me") }

    // Timeline
    func timeBuckets(trashed: Bool = false, personId: String? = nil) async throws -> [TimeBucketDTO] {
        var q = timelineQuery(trashed: trashed)
        if let personId { q.append(URLQueryItem(name: "personId", value: personId)) }
        return try await get("/timeline/buckets", query: q)
    }

    func timeBucket(_ bucket: String, trashed: Bool = false) async throws -> TimeBucketAssetsDTO {
        var q = timelineQuery(trashed: trashed)
        q.append(URLQueryItem(name: "timeBucket", value: bucket))
        q.append(URLQueryItem(name: "withCoordinates", value: "true"))
        return try await get("/timeline/bucket", query: q)
    }

    private nonisolated func timelineQuery(trashed: Bool) -> [URLQueryItem] {
        var q = [URLQueryItem(name: "withStacked", value: "true"), URLQueryItem(name: "order", value: "desc")]
        if trashed {
            q.append(URLQueryItem(name: "isTrashed", value: "true"))
        } else {
            q.append(URLQueryItem(name: "visibility", value: "timeline"))
        }
        return q
    }

    // Assets
    func asset(_ id: String) async throws -> AssetDTO { try await get("/assets/\(id)") }
    func stack(_ id: String) async throws -> StackDTO { try await get("/stacks/\(id)") }
    func faces(assetId: String) async throws -> [FaceDTO] {
        try await get("/faces", query: [URLQueryItem(name: "id", value: assetId)])
    }
    func delete(_ ids: [String], force: Bool) async throws {
        try await sendNoContent("DELETE", "/assets", body: AssetBulkDeleteBody(ids: ids, force: force))
    }
    func setFavorite(_ ids: [String], _ value: Bool) async throws {
        try await sendNoContent("PUT", "/assets", body: AssetBulkFavoriteBody(ids: ids, isFavorite: value))
    }

    nonisolated func thumbnailPath(_ id: String) -> String { "/assets/\(id)/thumbnail" }
    nonisolated func originalURL(_ id: String) -> URL { url("/assets/\(id)/original") }
    nonisolated func videoURL(_ id: String) -> URL { url("/assets/\(id)/video/playback") }

    // Trash
    @discardableResult func restoreAll() async throws -> Int {
        (try await send("POST", "/trash/restore", body: [String: String](), as: TrashResponseDTO.self)).count
    }
    @discardableResult func restore(_ ids: [String]) async throws -> Int {
        (try await send("POST", "/trash/restore/assets", body: BulkIdsBody(ids: ids), as: TrashResponseDTO.self)).count
    }
    @discardableResult func emptyTrash() async throws -> Int {
        (try await send("POST", "/trash/empty", body: [String: String](), as: TrashResponseDTO.self)).count
    }

    // Search
    func smartSearch(_ body: SmartSearchBody) async throws -> SearchAssetsPageDTO {
        (try await send("POST", "/search/smart", body: body, as: SearchResponseDTO.self)).assets
    }
    func metadataSearch(_ body: MetadataSearchBody) async throws -> SearchAssetsPageDTO {
        (try await send("POST", "/search/metadata", body: body, as: SearchResponseDTO.self)).assets
    }
    /// Which of these files the user has on the server, by checksum. Trash counts; a partner's photos don't.
    func assetIDs(withChecksums checksums: [String], ownedBy userID: String) async throws -> [String: String] {
        var found: [String: String] = [:]
        var cursor: String?
        repeat {
            let page = try await metadataSearch(
                MetadataSearchBody(
                    filter: SearchFilterDTO(checksum: .init(in: checksums)), size: 1000, cursor: cursor,
                    withExif: false))
            for item in page.items where item.ownerId == nil || item.ownerId == userID {
                if let checksum = item.checksum { found[checksum] = item.id }
            }
            cursor = page.nextCursor
        } while cursor != nil
        return found
    }
    /// The values the library has: "city", "state" or "country". With `state`, only the ones in that state.
    func suggestions(_ type: String, state: String? = nil) async throws -> [String] {
        var query = [URLQueryItem(name: "type", value: type)]
        if let state { query.append(URLQueryItem(name: "state", value: state)) }
        return try await get("/search/suggestions", query: query)
    }

    // People
    func people(page: Int, size: Int = 500) async throws -> PeopleResponseDTO {
        try await get(
            "/people",
            query: [
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "size", value: String(size)),
                URLQueryItem(name: "withHidden", value: "false"),
            ])
    }
    func personStatistics(_ id: String) async throws -> Int {
        (try await get("/people/\(id)/statistics", as: PersonStatisticsDTO.self)).assets
    }

    // Map
    func mapMarkers(after: Date? = nil, before: Date? = nil) async throws -> [MapMarkerDTO] {
        var q: [URLQueryItem] = []
        if let after { q.append(URLQueryItem(name: "fileCreatedAfter", value: ImmichCoding.fractional.format(after))) }
        if let before {
            q.append(URLQueryItem(name: "fileCreatedBefore", value: ImmichCoding.fractional.format(before)))
        }
        return try await get("/map/markers", query: q)
    }
    func reverseGeocode(lat: Double, lon: Double) async throws -> ReverseGeocodeDTO? {
        let r: [ReverseGeocodeDTO] = try await get(
            "/map/reverse-geocode",
            query: [
                URLQueryItem(name: "lat", value: String(lat)), URLQueryItem(name: "lon", value: String(lon)),
            ])
        return r.first
    }

    /// Pages through `/search/metadata` until exhausted or `limit` reached.
    func metadataSearchAll(
        filter: SearchFilterDTO, order: SearchOrderDTO? = SearchOrderDTO(), limit: Int = 20_000,
        withPeople: Bool = false, pageSize: Int = 1000
    ) async throws -> [AssetDTO] {
        var out: [AssetDTO] = []
        var cursor: String?
        repeat {
            try Task.checkCancellation()
            let page = try await metadataSearch(
                MetadataSearchBody(
                    filter: filter, size: pageSize, cursor: cursor, orderBy: order, withExif: true,
                    withPeople: withPeople))
            out.append(contentsOf: page.items)
            cursor = page.nextCursor
        } while cursor != nil && out.count < limit
        return out
    }
}
