import Foundation

/// A photo or video in this phone's Apple Photos that the server doesn't have yet.
nonisolated struct PhonePhoto: Equatable, Sendable {
    let asset: Asset
    /// The server's copy, once something has uploaded the photo. The phone's photo stays on screen until the timeline
    /// has that copy.
    var serverID: String?

    /// Lays the phone's photos among a month's photos from the server, both newest first.
    /// A photo whose copy is already in the month is left out, so the copy takes its place at once.
    static func merge(_ phone: [PhonePhoto], into server: [Asset]) -> [Asset] {
        guard !phone.isEmpty else { return server }
        let copies = Set(phone.compactMap(\.serverID))
        let arrived = copies.isEmpty ? [] : copies.intersection(server.lazy.map(\.id))
        let extra = phone.filter { photo in photo.serverID.map { !arrived.contains($0) } ?? true }.map(\.asset)
            .sorted { isNewer($0, than: $1) }
        guard !extra.isEmpty else { return server }
        var all: [Asset] = []
        all.reserveCapacity(server.count + extra.count)
        var next = 0
        for asset in server {
            while next < extra.count, isNewer(extra[next], than: asset) {
                all.append(extra[next])
                next += 1
            }
            all.append(asset)
        }
        return all + extra[next...]
    }

    /// Immich's order: by local day, then by the moment the photo was taken.
    private static func isNewer(_ a: Asset, than b: Asset) -> Bool {
        let days = (day(a), day(b))
        return days.0 != days.1 ? days.0 > days.1 : a.fileCreatedAt > b.fileCreatedAt
    }

    /// Local dates are wall-clock times in GMT, so a day is a whole number of days since the reference date.
    private static func day(_ asset: Asset) -> Double {
        (asset.localDate.timeIntervalSinceReferenceDate / 86_400).rounded(.down)
    }
}

extension Asset {
    private nonisolated static let phonePrefix = "phone:"

    /// The icon of a photo that isn't uploaded yet.
    nonisolated static let notUploadedSymbol = "icloud.slash"

    nonisolated static func phoneID(_ localIdentifier: String) -> String { phonePrefix + localIdentifier }

    /// The Apple Photos identifier in the ID of a photo that is only on this phone. Nil for the server's photos.
    nonisolated static func phoneIdentifier(in id: String) -> String? {
        id.hasPrefix(phonePrefix) ? String(id.dropFirst(phonePrefix.count)) : nil
    }

    /// The server doesn't know this photo: it can be looked at, shared and deleted, nothing else.
    nonisolated var isOnlyOnPhone: Bool { id.hasPrefix(Self.phonePrefix) }
}
