import Foundation

nonisolated enum WhatsNew {
    enum Emblem: Equatable, Sendable {
        case spell(SpellID)
        /// An SF Symbol, for something that isn't a spell.
        case symbol(String)
    }

    struct Feature: Equatable, Sendable {
        let emblem: Emblem
        let title: String
        let line: String
    }

    struct Entry: Equatable, Sendable {
        let version: String
        /// Three, the main one first. None for a release that is only ever an earlier update.
        let features: [Feature]
        let summary: [String]
    }

    /// App Store releases, newest first.
    static let log: [Entry] = [
        Entry(
            version: "1.1",
            features: [
                Feature(
                    emblem: .symbol("ipad"), title: "SpellBook, redesigned for iPad",
                    line: "A new Home with your photos up front, and spells that fill the screen."),
                Feature(
                    emblem: .spell(.silver), title: "By heart is a wall of photos",
                    line: "Your favorites hang together on one page."),
                Feature(
                    emblem: .spell(.spin), title: "Spin has a room of its own",
                    line: "On iPhone, painted in your photo's colors."),
            ], summary: ["Redesigned for iPad", "By heart is a wall of photos"]),
        Entry(version: "1.0", features: [], summary: ["First release"]),
    ]

    static func older(_ lhs: String, than rhs: String) -> Bool {
        let left = lhs.split(separator: ".").compactMap { Int($0) }
        let right = rhs.split(separator: ".").compactMap { Int($0) }
        for i in 0..<max(left.count, right.count) {
            let a = i < left.count ? left[i] : 0
            let b = i < right.count ? right[i] : 0
            if a != b { return a < b }
        }
        return false
    }

    struct History: Identifiable, Equatable, Sendable {
        let latest: Entry
        let earlier: [Entry]
        var id: String { latest.version }
    }

    static func history(for version: String, in entries: [Entry] = log) -> History? {
        let available = entries.drop { older(version, than: $0.version) }
        guard let latest = available.first, !latest.features.isEmpty else { return nil }
        return History(latest: latest, earlier: Array(available.dropFirst()))
    }

    enum Launch: Equatable {
        case markCurrentSeen
        case pending(History)
        case none
    }

    static func launch(
        version: String, seen: String?, signedIn: Bool, hasTimeline: Bool, in entries: [Entry] = log
    ) -> Launch {
        if seen == nil && !(signedIn && hasTimeline) { return .markCurrentSeen }
        guard let history = history(for: version, in: entries) else { return .none }
        if let seen, !older(seen, than: history.latest.version) { return .none }
        return .pending(history)
    }

    struct Photos {
        let assets: [Asset]
        let missing: Int
    }

    /// The library is already newest first. The timeline may have only a few buckets loaded.
    static func photos(
        count: Int, library: [Asset], timeline: [Asset], removed: Set<String> = [], favorites: [String: Bool] = [:]
    ) -> Photos {
        var selected: [Asset] = []
        var used = removed
        func take(_ candidates: [Asset], favoritesOnly: Bool) {
            for asset in candidates {
                if selected.count == count { break }
                guard asset.isImage, !asset.isPanorama, !asset.isTrashed else { continue }
                if favoritesOnly && !(favorites[asset.id] ?? asset.isFavorite) { continue }
                if used.insert(asset.id).inserted { selected.append(asset) }
            }
        }
        take(library, favoritesOnly: true)
        if selected.count < count {
            let newest = timeline.sorted(by: ByHeart.newestFirst)
            take(newest, favoritesOnly: true)
            take(newest, favoritesOnly: false)
            take(library, favoritesOnly: false)
        }
        return Photos(assets: selected, missing: count - selected.count)
    }

    /// The first `count` candidates that pass `check`, in their order, or those found within `limit`.
    /// One at a time: Vision blocks its thread, and as many checks at once as there are cores never finish.
    static func passing(
        _ candidates: [Asset], count: Int, limit: Duration = .seconds(3),
        check: @escaping @Sendable (Asset) async -> Bool
    ) async -> [Asset] {
        guard count > 0 else { return [] }
        let (passed, continuation) = AsyncStream.makeStream(of: Asset.self)
        // Not child tasks: those would be waited for, even when a check is stuck.
        let checks = Task.detached(priority: .userInitiated) {
            for asset in candidates {
                if Task.isCancelled { break }
                if await check(asset) { continuation.yield(asset) }
            }
            continuation.finish()
        }
        let timer = Task.detached {
            try? await Task.sleep(for: limit)
            continuation.finish()
        }
        defer {
            checks.cancel()
            timer.cancel()
        }
        var result: [Asset] = []
        for await asset in passed {
            result.append(asset)
            if result.count == count { break }
        }
        return result
    }
}
