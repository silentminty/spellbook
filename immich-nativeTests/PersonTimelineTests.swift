import CoreGraphics
import Foundation
import Testing
@testable import immich_native

struct PersonTimelineTests {
    @Test func favoritesThenLargestFacesWinAcrossDifferentDays() {
        let timeline = PersonTimeline(assets: [
            photo("newest", day: 4, face: 0.2),
            photo("largest", day: 2, face: 0.6),
            photo("same-day", day: 1, hour: 18, face: 0.8),
            photo("favorite", day: 1, face: 0.12, favorite: true),
        ])
        #expect(timeline.picks.map(\.id) == ["favorite", "largest"])
        #expect(timeline.picks.map(\.reason) == [.favorite, .largestFace])
    }

    @Test func newerWinsEqualFaceSizesAndExactTiesUseTheAssetID() {
        let timeline = PersonTimeline(assets: [
            photo("older", day: 1),
            photo("newer", day: 2),
            photo("b", day: 3),
            photo("a", day: 3),
        ])
        #expect(timeline.picks.map(\.id) == ["newer", "a"])
        #expect(timeline.picks.map(\.reason) == [.newest, .newest])
    }

    @Test func onlyMonthsWithoutAnAdequateFaceAllowTinyFaces() {
        let timeline = PersonTimeline(assets: [
            photo("tiny-favorite", day: 1, face: 0.09, favorite: true),
            photo("one-percent", day: 2, face: 0.10),
            photo("tiny-only", month: 2, day: 1, face: 0.09),
            photo("smaller-favorite", month: 2, day: 2, face: 0.03, favorite: true),
            photo("missing-face", month: 3, day: 1, face: nil),
        ])
        #expect(timeline.picks.map(\.id) == ["one-percent", "tiny-only", "smaller-favorite", "missing-face"])
    }

    @Test func moreThan120PicksKeepsTheHighestRankedPhotoPerMonth() {
        let sixtyMonths = (0..<60).flatMap { index in
            let year = 2019 + index / 12
            let month = index % 12 + 1
            return [
                photo("older-\(index)", year: year, month: month, day: 1),
                photo("favorite-\(index)", year: year, month: month, day: 2, favorite: true),
            ]
        }
        let atLimit = PersonTimeline(assets: sixtyMonths)
        #expect(atLimit.picks.count == 120)
        #expect(atLimit.years.first?.months.first?.cover.id == "older-0")

        let overLimit = PersonTimeline(assets: sixtyMonths + [photo("last", year: 2024, day: 1)])
        #expect(overLimit.picks.map(\.id) == (0..<60).map { "favorite-\($0)" } + ["last"])
        #expect(overLimit.years.first?.months.first?.cover.id == "favorite-0")
    }

    @Test func yearsAndMonthsAreOldestFirstAndVideosCountWithoutBeingPicked() {
        let timeline = PersonTimeline(assets: [
            photo("february-new", month: 2, day: 4, video: true, favorite: true),
            photo("january-favorite", day: 5, favorite: true),
            photo("january-first", day: 2),
            photo("discard", month: 3, day: 3, trashed: true),
            photo("december", year: 2023, month: 12, day: 1),
            photo("february-old", month: 2, day: 1, video: true),
        ])
        #expect(timeline.picks.map(\.id) == ["december", "january-first", "january-favorite"])
        #expect(
            timeline.assets.map(\.id) == [
                "december", "january-first", "january-favorite", "february-old", "february-new",
            ])
        #expect(timeline.years.map(\.id) == [2023, 2024])
        #expect(timeline.years.map(\.count) == [1, 4])
        let months = timeline.years.last?.months
        #expect(months?.map(\.id) == [202401, 202402])
        #expect(months?.map(\.cover.id) == ["january-first", "february-new"])
        #expect(
            months?.map { $0.assets.map(\.id) } == [
                ["january-first", "january-favorite"], ["february-old", "february-new"],
            ])
    }

    @Test func partnersRankEveryoneBySharedPhotosWithStableTies() {
        let timeline = PersonTimeline(assets: [
            photo("a", day: 1, partners: ["p1", "p2", "p3", "p4", "p5", "p6", "p7"]),
            photo("b", day: 2, partners: ["p2", "p3"], favorite: true),
            photo("c", day: 3, partners: ["p3"], favorite: true),
            photo("trashed", day: 4, partners: ["p7", "trash-only"], trashed: true),
            photo("video", day: 5, partners: ["p7", "video-only"], video: true),
        ])
        #expect(timeline.partners.map(\.id) == ["p3", "p2", "p1", "p4", "p5", "p6", "p7"])
        #expect(timeline.partners.map(\.count) == [3, 2, 1, 1, 1, 1, 1])
    }

    @Test func captureWallClockDeterminesTheDayMonthAndYear() {
        let timeline = PersonTimeline(assets: [
            photo("same-local-day", day: 1, hour: 23, offset: -10),
            photo("east", day: 1, hour: 1, offset: 14, favorite: true),
            photo("west", year: 2023, month: 12, day: 31, hour: 21, offset: -5),
            photo("next-local-day", day: 2, hour: 1, offset: 14),
        ])
        #expect(timeline.picks.map(\.id) == ["west", "east", "next-local-day"])
        #expect(timeline.years.map(\.id) == [2023, 2024])
        #expect(timeline.years.map(\.count) == [1, 3])
        #expect(timeline.years.flatMap(\.months).map(\.id) == [202312, 202401])
    }

    @Test func emptyPersonHasNoPicksPartnersOrYears() {
        let timeline = PersonTimeline(assets: [])
        #expect(timeline.picks.isEmpty)
        #expect(timeline.partners.isEmpty)
        #expect(timeline.years.isEmpty)
        #expect(timeline.assets.isEmpty)
    }

    @Test func recentsDeduplicatePersistAndStaySeparateByServer() throws {
        let suite = "PeopleRecentsTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = try #require(URL(string: "https://first.example"))
        let second = try #require(URL(string: "https://second.example"))
        let recents = PeopleRecents(server: first, defaults: defaults)
        #expect(recents.ids.isEmpty)

        for id in ["a", "b", "c", "d", "e", "f", "c"] { recents.recordOpen(id) }
        recents.recordOpen("")
        #expect(recents.ids == ["c", "f", "e", "d", "b"])
        #expect(PeopleRecents(server: first, defaults: defaults).ids == recents.ids)
        let other = PeopleRecents(server: second, defaults: defaults)
        other.recordOpen("g")
        #expect(other.ids == ["g"])
        #expect(recents.ids == ["c", "f", "e", "d", "b"])
    }

    private func photo(
        _ id: String, year: Int = 2024, month: Int = 1, day: Int, hour: Int = 12,
        offset: Double = 0, face: CGFloat? = 0.2, partners: Set<String> = [],
        video: Bool = false, favorite: Bool = false, trashed: Bool = false
    ) -> PersonAsset {
        let utc = LocalClock.date(year: year, month: month, day: day).addingTimeInterval((Double(hour) - offset) * 3600)
        let asset = Asset(
            id: id, fileCreatedAt: utc, localOffsetHours: offset, isImage: !video, ratio: 1,
            isFavorite: favorite, isTrashed: trashed)
        return PersonAsset(
            asset: asset, otherNamedPersonIDs: partners,
            faceBox: face.map { CGRect(x: 0, y: 0, width: $0, height: $0) })
    }
}
