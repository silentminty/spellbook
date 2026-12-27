import Foundation

/// An API-key permission the app uses (per the Immich v3.4.2 server controllers)
/// and a side-effect-free probe for it.
///
/// Immich checks the key's permissions in its auth guard, before any lookup:
/// a missing permission is always 403 ("Missing required permission: …"), while
/// an id that doesn't exist is 400 ("Not found or no … access"). Each probe
/// therefore targets the nil UUID: 403 = missing, any other answer = granted.
/// Nothing is read, changed or downloaded.
nonisolated struct KeyPermission: Identifiable, Hashable, Sendable {
    enum Status: Sendable { case granted, missing, unknown }

    /// Permission id, e.g. "asset.read".
    let id: String
    /// What it unlocks (group label on Connect).
    let feature: String
    /// Without it the app can't sign in or show the library.
    let required: Bool
    let method: String
    let path: String
    var query: [URLQueryItem] = []
    /// JSON body for write endpoints (ids that match nothing).
    var body: String? = nil

    static let nilID = "00000000-0000-0000-0000-000000000000"

    static let all: [KeyPermission] = [
        .init(id: "user.read", feature: "Required", required: true, method: "GET", path: "/users/me"),
        .init(id: "asset.read", feature: "Required", required: true, method: "GET", path: "/assets/\(nilID)"),
        .init(id: "asset.view", feature: "Required", required: true, method: "GET", path: "/assets/\(nilID)/thumbnail"),
        .init(
            id: "asset.delete", feature: "Delete & Trash", required: false, method: "POST",
            path: "/trash/restore/assets",
            body: #"{"ids":["\#(nilID)"]}"#),
        .init(
            id: "asset.download", feature: "Share", required: false, method: "GET", path: "/assets/\(nilID)/original"),
        .init(
            id: "asset.update", feature: "Favorites", required: false, method: "PUT", path: "/assets",
            body: #"{"ids":["\#(nilID)"]}"#),
        .init(id: "person.read", feature: "People", required: false, method: "GET", path: "/people/\(nilID)"),
        .init(
            id: "person.statistics", feature: "People", required: false, method: "GET",
            path: "/people/\(nilID)/statistics"),
        .init(
            id: "face.read", feature: "People", required: false, method: "GET", path: "/faces",
            query: [URLQueryItem(name: "id", value: nilID)]),
        .init(
            id: "map.search", feature: "Place names", required: false, method: "GET", path: "/map/reverse-geocode",
            query: [URLQueryItem(name: "lat", value: "0"), URLQueryItem(name: "lon", value: "0")]),
        .init(id: "stack.read", feature: "Stacks", required: false, method: "GET", path: "/stacks/\(nilID)"),
    ]

    /// Permissions grouped by feature, in display order.
    static func grouped(_ list: [KeyPermission] = all) -> [(feature: String, ids: [String])] {
        var out: [(feature: String, ids: [String])] = []
        for p in list {
            if let i = out.firstIndex(where: { $0.feature == p.feature }) {
                out[i].ids.append(p.id)
            } else {
                out.append((p.feature, [p.id]))
            }
        }
        return out
    }
}

extension ImmichClient {
    /// Status of one permission. Bypasses `check` so a probe never triggers the
    /// sign-out handler; 401, 5xx and network errors read as `.unknown`.
    func status(of p: KeyPermission) async -> KeyPermission.Status {
        var r = request(p.path, query: p.query, method: p.method)
        if let body = p.body {
            r.httpBody = Data(body.utf8)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        guard let (_, response) = try? await session.data(for: r),
            let code = (response as? HTTPURLResponse)?.statusCode
        else { return .unknown }
        switch code {
        case 403: return .missing
        case 401, 500...: return .unknown
        default: return .granted
        }
    }

    /// Probes every permission concurrently. Keyed by permission id.
    func permissionStatus(_ list: [KeyPermission] = KeyPermission.all) async -> [String: KeyPermission.Status] {
        await withTaskGroup(of: (String, KeyPermission.Status).self) { group in
            for p in list { group.addTask { (p.id, await self.status(of: p)) } }
            var out: [String: KeyPermission.Status] = [:]
            for await (id, s) in group { out[id] = s }
            return out
        }
    }
}
