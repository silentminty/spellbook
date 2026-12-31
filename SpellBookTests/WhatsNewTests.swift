import Foundation
import Testing
@testable import SpellBook

struct WhatsNewTests {
    private func entry(_ version: String) -> WhatsNew.Entry {
        WhatsNew.Entry(
            version: version,
            features: [
                .init(emblem: .symbol("ipad"), title: "Home", line: "Redesigned"),
                .init(emblem: .spell(.spin), title: "Spin", line: "Play"),
                .init(emblem: .spell(.silver), title: "By heart", line: "Favorites"),
            ], summary: ["Spin and By heart"])
    }

    @Test func versionsCompareComponents() {
        #expect(WhatsNew.older("1.9", than: "1.10"))
        #expect(WhatsNew.older("1.9.2", than: "1.9.10"))
        #expect(WhatsNew.older("1.10", than: "2"))
        #expect(!WhatsNew.older("1.0", than: "1.0.0"))
        #expect(!WhatsNew.older("1.0.0", than: "1.0"))
    }

    @Test func logIsCompleteAndNewestFirst() {
        for (newer, earlier) in zip(WhatsNew.log, WhatsNew.log.dropFirst()) {
            #expect(WhatsNew.older(earlier.version, than: newer.version))
        }
        for release in WhatsNew.log {
            #expect(!release.version.isEmpty)
            #expect((1...2).contains(release.summary.count))
            #expect(release.summary.allSatisfy { !$0.isEmpty })
            if release.version == "1.0" {
                #expect(release.features.isEmpty)
            } else {
                #expect(release.features.count == 3)
                #expect(release.features.allSatisfy { !$0.title.isEmpty && !$0.line.isEmpty })
            }
        }
        #expect(WhatsNew.history(for: "1.0") == nil)
        #expect(WhatsNew.history(for: "1.1")?.earlier.map(\.version) == ["1.0"])
    }

    @Test func newInstallReinstallAndUpdatesBeforeTracking() throws {
        let current = try #require(WhatsNew.history(for: "1.1"))
        for signedIn in [false, true] {
            for hasTimeline in [false, true] {
                let first = WhatsNew.launch(version: "1.1", seen: nil, signedIn: signedIn, hasTimeline: hasTimeline)
                #expect(first == (signedIn && hasTimeline ? .pending(current) : .markCurrentSeen))
                let waiting = WhatsNew.launch(version: "1.1", seen: "1.0", signedIn: signedIn, hasTimeline: hasTimeline)
                #expect(waiting == .pending(current))
                let seen = WhatsNew.launch(version: "1.1", seen: "1.1.0", signedIn: signedIn, hasTimeline: hasTimeline)
                #expect(seen == .none)
            }
        }
    }

    @Test func skippedReleasesFixesAndDowngrades() {
        let releases = [entry("2.0"), entry("1.10"), entry("1.9"), entry("1.8")]
        let history = WhatsNew.History(latest: releases[1], earlier: Array(releases.suffix(2)))
        #expect(WhatsNew.history(for: "1.10.1", in: releases) == history)
        #expect(WhatsNew.history(for: "1.7", in: releases) == nil)
        #expect(WhatsNew.history(for: "1.8", in: releases)?.earlier.isEmpty == true)
        func launch(_ seen: String) -> WhatsNew.Launch {
            WhatsNew.launch(version: "1.10.1", seen: seen, signedIn: true, hasTimeline: true, in: releases)
        }
        #expect(launch("1.8") == .pending(history))
        #expect(launch("1.10") == .none)
        #expect(launch("2.0") == .none)
    }

    private func photo(_ id: String, _ date: Double, favorite: Bool = false) -> Asset {
        Asset(
            id: id, fileCreatedAt: Date(timeIntervalSince1970: date), localOffsetHours: 0, isImage: true,
            ratio: 1, isFavorite: favorite, isTrashed: false)
    }

    @Test func favoritesThenNewestAcrossLoadedPhotos() {
        let favorite = photo("favorite", 1, favorite: true)
        let recent = photo("recent", 5)
        let older = photo("older", 3)
        let timeline = [older, favorite, recent, recent]
        let chosen = WhatsNew.photos(count: 3, library: [recent, older, favorite], timeline: timeline)
        #expect(chosen.assets.map(\.id) == ["favorite", "recent", "older"])
        #expect(chosen.missing == 0)
        let edited = WhatsNew.photos(
            count: 2, library: [], timeline: timeline, favorites: ["older": true, "favorite": false])
        #expect(edited.assets.map(\.id) == ["older", "recent"])
    }

    private actor Running {
        var now = 0
        var most = 0
        func start() {
            now += 1
            most = max(most, now)
        }
        func end() { now -= 1 }
    }

    @Test func paperIsLeftOutInOrderOnePhotoAtATime() async {
        let photos = (0..<12).map { photo("\($0)", Double(-$0)) }
        let running = Running()
        let chosen = await WhatsNew.passing(photos, count: 3, limit: .seconds(60)) { asset in
            await running.start()
            await Task.yield()
            await running.end()
            return !["1", "2", "4"].contains(asset.id)
        }
        #expect(chosen.map(\.id) == ["0", "3", "5"])
        #expect(await running.most == 1)
        let none = await WhatsNew.passing(photos, count: 3, limit: .seconds(60)) { _ in false }
        #expect(none.isEmpty)
    }

    @Test func aStuckCheckIsNotWaitedFor() async {
        let (never, open) = AsyncStream.makeStream(of: Void.self)
        let photos = (0..<3).map { photo("\($0)", Double(-$0)) }
        let chosen = await WhatsNew.passing(photos, count: 3, limit: .milliseconds(200)) { _ in
            // Ignores being cancelled, as Vision does.
            await Task.detached { for await _ in never {} }.value
            return true
        }
        #expect(chosen.isEmpty)
        open.finish()
    }

    @Test func skipsUnsuitablePhotosAndCountsGaps() {
        var video = photo("video", 6, favorite: true)
        video.isImage = false
        var panorama = photo("wide", 5)
        panorama.ratio = 3
        var trash = photo("trash", 4, favorite: true)
        trash.isTrashed = true
        let assets = [video, panorama, trash, photo("deleted", 3), photo("only", 1)]
        let chosen = WhatsNew.photos(count: 6, library: assets, timeline: assets, removed: ["deleted"])
        #expect(chosen.assets.map(\.id) == ["only"])
        #expect(chosen.missing == 5)
        #expect(WhatsNew.photos(count: 3, library: [], timeline: []).missing == 3)
    }
}
