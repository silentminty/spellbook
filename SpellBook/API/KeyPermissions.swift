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
    /// What the app needs it for, shown under its name.
    let use: String
    /// Without it the app can't sign in or show the library.
    let required: Bool
    /// What the person loses when this optional permission is missing.
    var missingEffect: String? = nil
    let method: String
    let path: String
    var query: [URLQueryItem] = []
    /// JSON body for write endpoints (ids that match nothing).
    var body: String? = nil

    static let nilID = "00000000-0000-0000-0000-000000000000"

    /// In the order of Immich's own list (web › Account Settings › API Keys), so the two can be read side by side.
    static let all: [KeyPermission] = [
        .init(
            id: "asset.read", use: "Load your library and search it", required: true, method: "GET",
            path: "/assets/\(nilID)"),
        .init(
            id: "asset.update", use: "Mark favorites", required: false,
            missingEffect: "you can't mark favorites", method: "PUT", path: "/assets",
            body: #"{"ids":["\#(nilID)"]}"#),
        .init(
            id: "asset.delete", use: "Delete photos, and restore or empty the Trash", required: false,
            missingEffect: "you can't delete or restore photos", method: "POST",
            path: "/trash/restore/assets", body: #"{"ids":["\#(nilID)"]}"#),
        .init(
            id: "asset.view", use: "Show photos and play videos", required: true, method: "GET",
            path: "/assets/\(nilID)/thumbnail"),
        .init(
            id: "asset.download", use: "Share originals, and show 360° photos in full quality", required: false,
            missingEffect: "you can't share originals",
            method: "GET", path: "/assets/\(nilID)/original"),
        .init(
            id: "face.read", use: "Show who is in a photo, and line up faces in People over time", required: false,
            missingEffect: "you can't see who is in a photo",
            method: "GET", path: "/faces", query: [URLQueryItem(name: "id", value: nilID)]),
        .init(
            id: "map.search", use: "Name the places offered as your home location", required: false,
            missingEffect: "the places offered as your home have no names", method: "GET",
            path: "/map/reverse-geocode",
            query: [URLQueryItem(name: "lat", value: "0"), URLQueryItem(name: "lon", value: "0")]),
        .init(
            id: "person.read", use: "Show the people in your library, and search by name", required: false,
            missingEffect: "you can't see the people in your library",
            method: "GET", path: "/people/\(nilID)"),
        .init(
            id: "person.statistics", use: "Count each person's photos, to show the most photographed first",
            required: false,
            missingEffect: "people aren't sorted by how often they're photographed", method: "GET",
            path: "/people/\(nilID)/statistics"),
        .init(
            id: "stack.read", use: "Open stacked photos", required: false,
            missingEffect: "you can't open stacked photos", method: "GET", path: "/stacks/\(nilID)"),
        .init(id: "user.read", use: "Sign in and show your name", required: true, method: "GET", path: "/users/me"),
    ]

    static let requiredOnes = all.filter(\.required)
    static let optionalOnes = all.filter { !$0.required }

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
        guard let (_, response) = try? await load(r),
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
