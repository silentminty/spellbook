import Foundation
import Testing
@testable import immich_native

/// Answers searches when the test says so, in any order.
private final class FakeServer {
    struct Failure: Error {}

    private(set) var smartBodies: [SmartSearchBody] = []
    private(set) var metadataBodies: [MetadataSearchBody] = []
    /// Who is in a photo; asked for the top results.
    var people: [String: PersonDTO] = [:]
    private var waiting: [Int: CheckedContinuation<SearchAssetsPageDTO, Error>] = [:]

    var requestCount: Int { smartBodies.count + metadataBodies.count }

    var source: SearchSource {
        SearchSource(
            smart: { try await self.smart($0) }, metadata: { try await self.metadata($0) },
            people: { id in await self.people[id].map { [$0] } ?? [] },
            parser: { QueryParser(people: [], cities: [], countries: []) }, remember: { _ in })
    }

    private func smart(_ body: SmartSearchBody) async throws -> SearchAssetsPageDTO {
        smartBodies.append(body)
        return try await answer(to: requestCount - 1)
    }

    private func metadata(_ body: MetadataSearchBody) async throws -> SearchAssetsPageDTO {
        metadataBodies.append(body)
        return try await answer(to: requestCount - 1)
    }

    private func answer(to request: Int) async throws -> SearchAssetsPageDTO {
        try await withCheckedThrowingContinuation { waiting[request] = $0 }
    }

    /// Photos "name0", "name1" and so on.
    func answer(_ request: Int, _ name: String, count: Int, next: String? = nil) throws {
        let items = try (0..<count).map { number in
            let json = #"{"id":"\#(name)\#(number)","type":"IMAGE","fileCreatedAt":"2025-12-10T18:42:00.000Z"}"#
            return try ImmichCoding.decoder().decode(AssetDTO.self, from: Data(json.utf8))
        }
        waiting.removeValue(forKey: request)?.resume(returning: SearchAssetsPageDTO(items: items, nextCursor: next))
    }

    func fail(_ request: Int) { waiting.removeValue(forKey: request)?.resume(throwing: Failure()) }
}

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

struct SearchModelTests {
    private let server = FakeServer()

    private func model(typingPause: Duration = .zero) -> SearchModel {
        SearchModel(source: server.source, typingPause: typingPause)
    }

    /// A Smart search for "beach" with its first 100 results.
    private func searched() async throws -> SearchModel {
        let model = model()
        model.text = "beach"
        try await wait { server.requestCount == 1 }
        try server.answer(0, "beach", count: 100)
        try await wait { !model.isSearching }
        return model
    }

    private func wait(until done: () -> Bool) async throws { try await immich_nativeTests.wait(until: done) }

    @Test func onlyASearchWithWordsForTheServerCanSortByDate() {
        let model = model()
        model.text = "2024"
        #expect(!model.canSortNewest)
        model.text = "beach 2024"
        #expect(model.canSortNewest)
        model.mode = .filename
        #expect(!model.canSortNewest)
    }

    @Test func aStateIsAskedForAsAFilterAndItsCitiesOnce() async throws {
        var source = server.source
        source.parser = { QueryParser(people: [], cities: [], countries: [], states: ["Colorado"]) }
        var asked: [String] = []
        source.cities = {
            asked.append($0); return ["Denver"]
        }
        let model = SearchModel(source: source, typingPause: .zero)
        model.text = "Colorado"
        try await wait { server.metadataBodies.count == 1 && model.countable != nil }
        #expect(server.metadataBodies[0].filter.state?.eq == "Colorado")
        #expect(model.countable?.stateCities == ["denver"])
        model.text = "Colorado 2024"
        try await wait { server.metadataBodies.count == 2 }
        #expect(asked == ["Colorado"])
        #expect(model.countableYearless?.states == ["Colorado"])
    }

    @Test func pickingAYearRewritesTheWords() {
        let model = model()
        model.text = "beach 2023"
        #expect(model.selectedYear == 2023)
        #expect(model.yearless.words == "beach")
        model.pick(year: 2024)
        #expect(model.text == "beach 2024")
        #expect(model.selectedYear == 2024)
    }

    @Test func newestSortsTheLoadedPhotosByDate() async throws {
        let model = try await searched()
        let server = model.results.map(\.id)
        model.newestFirst = true
        // They were all taken at once, so the ids settle it.
        #expect(model.shownResults.map(\.id) == server.sorted(by: >))
        model.newestFirst = false
        #expect(model.shownResults.map(\.id) == server)
    }

    @Test func aSearchSendsOneRequest() async throws {
        let model = try await searched()
        try await settle()
        #expect(server.smartBodies.map(\.size) == [100])
        #expect(model.results.count == 100)
        #expect(model.canLoadMore)
    }

    @Test func askingForMoreManyTimesAtOnceSendsOneRequest() async throws {
        let model = try await searched()
        for _ in 0..<6 { model.loadMore() }
        #expect(model.isSearching)
        try await wait { server.requestCount == 2 }
        model.loadMore()
        try await settle()
        #expect(server.smartBodies.map(\.size) == [100, 250])

        try server.answer(1, "beach", count: 250)
        try await wait { !model.isSearching }
        #expect(model.results.map(\.id) == (0..<250).map { "beach\($0)" })
    }

    @Test func moreStopsAtTheLastResult() async throws {
        let model = try await searched()
        model.loadMore()
        try await wait { server.requestCount == 2 }
        try server.answer(1, "beach", count: 130)
        try await wait { !model.isSearching }
        #expect(!model.canLoadMore)
        model.loadMore()
        try await settle()
        #expect(server.requestCount == 2)
    }

    @Test func aFailedMoreCanBeAskedForAgain() async throws {
        let model = try await searched()
        model.loadMore()
        try await wait { server.requestCount == 2 }
        server.fail(1)
        try await wait { !model.isSearching }
        #expect(model.error != nil)
        #expect(model.results.count == 100)
        model.loadMore()
        #expect(model.error == nil)
        try await wait { server.requestCount == 3 }
        #expect(server.smartBodies.map(\.size) == [100, 250, 250])
    }

    @Test func aLateAnswerNeverReplacesANewerSearch() async throws {
        let model = model()
        model.text = "beach"
        try await wait { server.requestCount == 1 }
        model.text = "forest"
        try await wait { server.requestCount == 2 }
        try server.answer(1, "forest", count: 5)
        try await wait { !model.isSearching }
        try server.answer(0, "beach", count: 100)
        try await settle()
        #expect(model.results.map(\.id) == (0..<5).map { "forest\($0)" })
        #expect(!model.canLoadMore)
    }

    @Test func aLateAnswerLeavesTheNewerSearchRunning() async throws {
        let model = model()
        model.text = "beach"
        try await wait { server.requestCount == 1 }
        model.text = "forest"
        try await wait { server.requestCount == 2 }
        try server.answer(0, "beach", count: 100)
        try await settle()
        #expect(model.isSearching)
        #expect(model.results.isEmpty)
    }

    @Test func aNewSearchReplacesARequestForMore() async throws {
        let model = try await searched()
        model.loadMore()
        try await wait { server.requestCount == 2 }
        model.text = "forest"
        try await wait { server.requestCount == 3 }
        try server.answer(2, "forest", count: 5)
        try await wait { model.results.count == 5 }
        try server.answer(1, "beach", count: 250)
        try await settle()
        #expect(model.results.count == 5)
    }

    @Test func noMoreIsAskedForWhileANewSearchWaitsForTyping() async throws {
        let model = model(typingPause: .seconds(60))
        model.text = "beach"
        model.submit()
        try await wait { server.requestCount == 1 }
        try server.answer(0, "beach", count: 100)
        try await wait { !model.isSearching }
        model.text = "beach sunset"
        model.loadMore()
        try await settle()
        #expect(server.requestCount == 1)
        #expect(!model.isSearching)
    }

    @Test func afterAFailedSearchTheOldResultsDoNotGrow() async throws {
        let model = try await searched()
        model.text = "forest"
        try await wait { server.requestCount == 2 }
        server.fail(1)
        try await wait { !model.isSearching }
        model.loadMore()
        try await settle()
        #expect(server.requestCount == 2)
        #expect(model.error != nil)
    }

    @Test func clearingTheTextDropsTheAnswer() async throws {
        let model = model()
        model.text = "beach"
        try await wait { server.requestCount == 1 }
        model.text = ""
        #expect(!model.isSearching)
        try server.answer(0, "beach", count: 100)
        try await settle()
        #expect(model.results.isEmpty)
        #expect(!model.searchedOnce)
    }

    @Test func otherModesGoOnFromTheCursor() async throws {
        let model = model()
        model.mode = .filename
        model.text = "IMG"
        try await wait { server.requestCount == 1 }
        try server.answer(0, "first", count: 100, next: "page2")
        try await wait { !model.isSearching }
        for _ in 0..<6 { model.loadMore() }
        try await wait { server.requestCount == 2 }
        try server.answer(1, "second", count: 20)
        try await wait { !model.isSearching }
        #expect(server.metadataBodies.map(\.cursor) == [nil, "page2"])
        #expect(model.results.count == 120)
        #expect(!model.canLoadMore)
    }

    @Test func aSeasonWithoutAYearAsksForEveryYearAtOnce() async throws {
        let model = model()
        model.text = "summer two years ago"
        try await wait { server.requestCount == 1 }
        let filter = try #require(server.metadataBodies.first).filter
        // Twenty summers, of which only the one in the year asked for can match.
        #expect(filter.or?.count == 20)
        #expect(filter.or?.allSatisfy { $0.takenAt != nil } == true)
        #expect(filter.takenAt != nil)
        model.removeChip(try #require(model.chips.first { $0.phrase == "summer" }))
        #expect(model.text == "two years ago")
    }

    @Test func anotherModeSearchesForTheWholeText() async throws {
        let model = model()
        model.text = "summer beach"
        #expect(model.chips.count == 1)
        model.mode = .filename
        #expect(model.chips.isEmpty)
        try await wait { server.requestCount == 1 }
        let filter = try #require(server.metadataBodies.first).filter
        #expect(filter.originalFileName?.like == "summer beach")
        #expect(filter.or == nil)
        model.mode = .smart
        #expect(model.chips.map(\.phrase) == ["summer"])
    }

    @Test func thePeopleInTheTopResultsAreShown() async throws {
        server.people = ["beach0": PersonDTO(id: "p", name: "Maya"), "beach3": PersonDTO(id: "p", name: "Maya")]
        let model = try await searched()
        try await wait { !model.faces.isEmpty }
        #expect(model.faces.map(\.name) == ["Maya"])
        #expect(model.faces.first?.count == 2)
    }
}

extension SearchModelTests {
    @Test func aKeptSearchRunsAgainAtFullHeightAndItsResultsAreCurrent() async throws {
        let model = model()
        model.open(KeptSearch(words: "beach", mode: .smart))
        #expect(model.openings > 0)
        try await wait { server.requestCount == 1 }
        #expect(model.currentResults.isEmpty)
        try server.answer(0, "beach", count: 3)
        try await wait { !model.isSearching }
        try await settle()
        #expect(server.requestCount == 1)
        #expect(model.currentResults.count == 3)
        model.text = "snow"
        #expect(model.currentResults.isEmpty)
    }
}
