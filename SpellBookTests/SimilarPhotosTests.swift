import CoreGraphics
import Foundation
import Testing
@testable import SpellBook

private struct TimedOut: Error {}

private func wait(until done: () -> Bool) async throws {
    let end = ContinuousClock.now + .seconds(10)
    while !done() {
        guard ContinuousClock.now < end else { throw TimedOut() }
        try await Task.sleep(for: .milliseconds(5))
    }
}

/// Lets everything that could still happen happen, before a test says that something didn't.
private func settle() async throws { try await Task.sleep(for: .milliseconds(100)) }

private func photo(_ id: String, city: String? = nil) -> Asset {
    var photo = Asset(
        id: id, fileCreatedAt: LocalClock.date(year: 2026, month: 12, day: 1), localOffsetHours: 0, isImage: true,
        ratio: 1, isFavorite: false, isTrashed: false)
    photo.city = city
    return photo
}

private func dto(_ id: String, city: String? = nil, people: [(String, String)] = []) throws -> AssetDTO {
    let json: [String: Any] = [
        "id": id, "type": "IMAGE", "fileCreatedAt": "2026-12-01T12:00:00.000Z",
        "exifInfo": ["city": city as Any? ?? NSNull()],
        "people": people.map { ["id": $0.0, "name": $0.1] },
    ]
    return try ImmichCoding.decoder().decode(AssetDTO.self, from: JSONSerialization.data(withJSONObject: json))
}

/// Answers when the test says so, in any order.
private final class FakeServer {
    private(set) var bodies: [SmartSearchBody] = []
    private(set) var detailRequests: [String] = []
    var details: [String: AssetDTO] = [:]
    private var waiting: [Int: CheckedContinuation<SearchAssetsPageDTO, Error>] = [:]

    var source: SimilarSource {
        SimilarSource(search: { try await self.search($0) }, details: { try await self.describe($0) })
    }

    private func search(_ body: SmartSearchBody) async throws -> SearchAssetsPageDTO {
        bodies.append(body)
        let request = bodies.count - 1
        return try await withCheckedThrowingContinuation { waiting[request] = $0 }
    }

    private func describe(_ id: String) throws -> AssetDTO {
        detailRequests.append(id)
        guard let found = details[id] else { throw ImmichError.offline }
        return found
    }

    func answer(_ request: Int, _ ids: [String], city: String? = nil) throws {
        let items = try ids.map { try dto($0, city: city) }
        waiting.removeValue(forKey: request)?.resume(returning: SearchAssetsPageDTO(items: items, nextCursor: nil))
    }

    func fail(_ request: Int, _ error: Error) { waiting.removeValue(forKey: request)?.resume(throwing: error) }
}

struct SimilarPhotosTests {
    private let server = FakeServer()

    private func opened(_ first: Asset = photo("a")) async throws -> SimilarPhotos {
        let page = SimilarPhotos(photo: first, source: server.source)
        page.load()
        try await wait(until: { server.bodies.count == 1 })
        return page
    }

    private func ids(_ page: SimilarPhotos, without removed: Set<String> = []) -> [String]? {
        page.results(without: removed)?.map(\.id)
    }

    @Test func thePhotoIsAskedForAndLeftOutOfItsOwnResults() async throws {
        let page = try await opened()
        #expect(server.bodies[0].queryAssetId == "a" && server.bodies[0].query == nil)
        #expect(server.bodies[0].filter == nil)
        try server.answer(0, ["a", "b", "c"])
        try await wait(until: { page.results(without: []) != nil })
        #expect(ids(page) == ["b", "c"])
        #expect(ids(page, without: ["b"]) == ["c"])
    }

    @Test func theBodyHasNoWordsAtAll() throws {
        let data = try ImmichCoding.encoder().encode(SmartSearchBody(queryAssetId: "a"))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["query"] == nil && json["queryAssetId"] as? String == "a")
    }

    @Test func aPhotoThatWasInTheMiddleBeforeAsksNothing() async throws {
        server.details = ["a": try dto("a"), "b": try dto("b")]
        let page = try await opened()
        try server.answer(0, ["b", "c"])
        try await wait(until: { page.results(without: []) != nil })
        page.move(to: photo("b"))
        try await wait(until: { server.bodies.count == 2 })
        try server.answer(1, ["a", "d"])
        try await wait(until: { page.results(without: []) != nil })
        #expect(page.current.photo.id == "b" && ids(page) == ["a", "d"])

        page.move(to: photo("a"))
        #expect(page.current.photo.id == "a" && ids(page) == ["b", "c"])
        page.move(to: photo("b"))
        #expect(ids(page) == ["a", "d"])
        try await settle()
        #expect(server.bodies.count == 2)
        #expect(server.detailRequests.sorted() == ["a", "b"])
    }

    @Test func aLateAnswerNeverShowsForAnotherPhoto() async throws {
        let page = try await opened()
        page.move(to: photo("b"))
        try await wait(until: { server.bodies.count == 2 })
        try server.answer(0, ["late"])
        try await settle()
        #expect(ids(page) == nil)
        try server.answer(1, ["d"])
        try await wait(until: { page.results(without: []) != nil })
        #expect(ids(page) == ["d"])
        page.move(to: photo("a"))
        #expect(ids(page) == ["late"])
    }

    @Test func backLeavesTheGridAndThenThePage() async throws {
        let page = try await opened()
        #expect(!page.canStepBack && !page.stepBack())
        page.showsAll = true
        #expect(page.canStepBack && page.stepBack())
        #expect(!page.showsAll && !page.canStepBack)
        page.move(to: photo("b"))
        #expect(!page.canStepBack && !page.stepBack() && page.current.photo.id == "b")
    }

    @Test func aPhotoMovedToTheMiddleClosesTheGrid() async throws {
        let page = try await opened()
        page.showsAll = true
        page.move(to: photo("a"))
        #expect(!page.showsAll && page.steps.count == 1)
        page.showsAll = true
        page.move(to: photo("b"))
        #expect(!page.showsAll && page.steps.map(\.photo.id) == ["a", "b"])
    }

    @Test func theChipsComeFromThePhotoAndTheSearchDoesNotWaitForThem() async throws {
        server.details["a"] = try dto("a", city: "Porto", people: [("p0", ""), ("p1", "Maya"), ("p2", "Sam")])
        let page = try await opened()
        try await wait(until: { page.chips.count == 3 })
        #expect(page.chips == [.anywhere, .place(city: "Porto"), .person(id: "p1", name: "Maya")])
        #expect(page.results(without: []) == nil)
    }

    @Test func aChosenChipNarrowsTheSearchAndStaysWithTheNextPhoto() async throws {
        server.details["a"] = try dto("a", people: [("p1", "Maya")])
        server.details["b"] = try dto("b", people: [("p2", "Sam"), ("p1", "Maya")])
        let page = try await opened()
        try await wait(until: { page.chips.count == 2 })
        page.choose(.person(id: "p1", name: "Maya"))
        try await wait(until: { server.bodies.count == 2 })
        #expect(server.bodies[1].filter?.personIds?.all == ["p1"])
        page.move(to: photo("b"))
        #expect(page.current.chip == .person(id: "p1", name: "Maya"))
        try await wait(until: { server.bodies.count == 3 })
        #expect(server.bodies[2].filter?.personIds?.all == ["p1"])
        #expect(page.chips == [.anywhere, .person(id: "p1", name: "Maya")])
    }

    @Test func samePlaceStaysOnlyForAPhotoFromThere() {
        let porto = SimilarChip.place(city: "Porto")
        #expect(porto.filter?.city?.eq == "Porto")
        #expect(SimilarRules.carried(porto, to: photo("b", city: "Porto")) == porto)
        #expect(SimilarRules.carried(porto, to: photo("b", city: "Paris")) == .anywhere)
        #expect(SimilarRules.carried(porto, to: photo("b")) == .anywhere)
        #expect(SimilarRules.carried(.anywhere, to: photo("b")) == .anywhere)
    }

    @Test func aPhotoImmichHasNotLookedAtSaysSo() async throws {
        let page = try await opened()
        server.fail(0, ImmichError.http(400, "Asset a has no embedding"))
        try await wait(until: { page.failure != nil })
        #expect(page.failure == .unseen)
    }

    @Test func aFailedSearchCanBeTriedAgain() async throws {
        let page = try await opened()
        server.fail(0, ImmichError.http(400, "Smart search is not enabled"))
        try await wait(until: { page.failure != nil })
        #expect(page.failure != .unseen)
        page.retry()
        try await wait(until: { server.bodies.count == 2 })
        #expect(page.failure == nil)
    }

    @Test func deletedPhotosDoNotComeBackToTheMiddle() async throws {
        let page = try await opened()
        page.move(to: photo("b"))
        page.move(to: photo("c"))
        page.forget(["b"])
        #expect(page.steps.map(\.photo.id) == ["a", "c"])
        page.forget(["a", "c"])
        #expect(page.steps.map(\.photo.id) == ["a"])
    }
}

struct SimilarLayoutTests {
    nonisolated private static let widths: [CGFloat] = [375, 393, 402, 430, 440]

    /// Every page has its margins taken off; the heights go from a small phone's to a large one's.
    nonisolated private static let sizes = widths.flatMap { width in
        [390.0, 450, 560, 660].map { CGSize(width: width - 30, height: $0) }
    }

    @Test(arguments: sizes)
    func phoneKeepsTheSameEighteenPlaces(size: CGSize) {
        check(.phone, in: size, limit: 18)
        let places = SimilarLayout.phone.place(count: 18, in: size)
        let scale = min(size.width / 360, size.height / 524, 1.2)
        #expect(places.middle.width == 140 * scale)
        #expect(abs(places.near[0].midX - (size.width / 2 - 67.5 * scale)) < 0.01)
        #expect(abs(places.far[0].midY - (size.height / 2 - 150 * scale)) < 0.01)
    }

    /// Space left after the title, chips and margins, including a narrow iPad window.
    @Test(arguments: [
        CGSize(width: 714, height: 892), CGSize(width: 1002, height: 1136),
        CGSize(width: 1000, height: 700), CGSize(width: 1150, height: 580), CGSize(width: 1346, height: 804),
        CGSize(width: 290, height: 420), CGSize(width: 520, height: 300),
    ])
    func padFitsTwentyFourPlaces(size: CGSize) {
        check(.pad, in: size, limit: 24)
    }

    @Test func padSpreadsTheSixClosestAlongTheLongAxis() {
        let tall = SimilarLayout.pad.place(count: 24, in: CGSize(width: 790, height: 1000))
        let wide = SimilarLayout.pad.place(count: 24, in: CGSize(width: 1100, height: 700))
        for places in [tall, wide] {
            #expect(places.middle.width == 220)
            #expect(places.near.allSatisfy { $0.width == 130 })
        }
        #expect(tall.near[0].midY < tall.middle.minY)
        #expect(wide.near[0].midX > wide.middle.maxX)
    }

    private func check(_ layout: SimilarLayout, in size: CGSize, limit: Int) {
        #expect(layout.limit == limit)
        let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -0.01, dy: -0.01)
        for count in 0...(limit + 2) {
            let places = layout.place(count: count, in: size)
            #expect(places.near.count == min(count, 6))
            #expect(places.far.count == min(max(count - 6, 0), limit - 6))
            let all = [places.middle] + places.near + places.far
            for (i, rect) in all.enumerated() {
                #expect(rect.width >= Tokens.tapTarget)
                #expect(bounds.contains(rect), "\(count) photos: \(rect) leaves \(size)")
                for other in all.dropFirst(i + 1) {
                    #expect(!rect.intersects(other), "\(count) photos: \(rect) and \(other)")
                }
            }
        }
    }

    @Test(arguments: sizes)
    func theMiddleIsLargestAndEveryPhotoCanBeTapped(size: CGSize) {
        let places = SimilarLayout.phone.place(count: 18, in: size)
        #expect(places.near.allSatisfy { $0.width < places.middle.width })
        #expect(places.far.allSatisfy { $0.width < places.near[0].width && $0.width >= Tokens.tapTarget })
        #expect(abs(places.middle.midX - size.width / 2) < 0.01)
    }
}
