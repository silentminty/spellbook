import Foundation
import Testing
@testable import immich_native

struct SearchUnderstandingTests {
    private let parser = QueryParser(people: [("s", "Sam")], cities: ["Tokyo"], countries: [], firstYear: 2020)

    /// What the app makes of a model's answer about `text`.
    private func check(_ text: String, time: String = "", shows: String) -> SearchUnderstanding? {
        let parsed = parser.parse(text)
        return SearchUnderstanding.check(
            SearchAnswer(time: time, shows: shows), remainder: parsed.remainder, chips: parsed.chips, parser: parser)
    }

    @Test func threeWordsLeftOverAreWorthAsking() {
        #expect(SearchUnderstanding.isWorthAsking("that big dinner"))
        #expect(!SearchUnderstanding.isWorthAsking("big dinner"))
        #expect(!SearchUnderstanding.isWorthAsking("big dinner ,"))
    }

    @Test func whatThePhotoShowsReplacesTheWords() {
        let better = check("that dinner with Sam in Tokyo", shows: "Dinner.")
        #expect(better?.query == "dinner")
        #expect(better?.remainder == "that dinner with in")
        #expect(better?.times == [])
    }

    @Test func recognizedNamesAndPlacesAreTakenOut() {
        #expect(check("that dinner with Sam in Tokyo", shows: "Sam's dinner in Tokyo")?.shows == "dinner in")
    }

    @Test func anEmptyOrLongAnswerIsIgnored() {
        #expect(check("the one with candles", shows: "") == nil)
        #expect(check("the one with candles", shows: "a cake with many lit candles") == nil)
        #expect(check("that dinner with Sam", shows: "Sam") == nil)
    }

    @Test func theSameWordsAreNoBetterSearch() {
        #expect(check("red car outside", shows: "Red car outside.") == nil)
    }

    @Test func timeWordsTheAppKnowsBecomeAFilter() throws {
        // Time words that are still among the words left over.
        let better = try #require(
            SearchUnderstanding.check(
                SearchAnswer(time: "last summer", shows: "cake"), remainder: "cake on a table last summer.", chips: [],
                parser: parser))
        #expect(better.times.map(\.phrase) == ["last summer"])
        #expect(better.remainder == "cake on a table")
        #expect(better.shows == "cake")
    }

    @Test func madeUpTimeWordsAreIgnored() {
        #expect(check("cake on a table", time: "last summer", shows: "cake")?.times == [])
        #expect(check("cake on a table", time: "2019", shows: "cake on a table") == nil)
    }

    @Test func timeWordsTheAppDoesNotKnowAreIgnored() {
        let better = check("cake a while back", time: "a while back", shows: "cake")
        #expect(better?.times == [])
        #expect(better?.remainder == "cake a while back")
    }

    @Test func recognizedWordsTakeTheirKindInTheSentence() {
        let text = "that dinner with Sam in Tokyo two years ago."
        let parsed = parser.parse("that dinner with Sam in Tokyo two years ago")
        let selections = SearchSelection.read(text, chips: parsed.chips, remainder: parsed.remainder, shows: "dinner")
        let words = SearchSelection.words(of: text, selections: selections, shows: "dinner")
        #expect(words.map(\.text).joined(separator: " ") == text)
        #expect(
            words.map(\.kind) == [
                nil, .look, nil, .person(id: "s"), nil, .place, .time, .time, .time,
            ])
        #expect(
            selections.map(\.name) == ["dinner", "Sam", "Tokyo", parsed.chips.first { $0.icon == "calendar" }?.label])
    }

    @Test func wordsTheModelWasNotAskedAboutStayPlain() {
        let parsed = parser.parse("red car with Sam")
        let selections = SearchSelection.read("red car with Sam", chips: parsed.chips, remainder: parsed.remainder)
        #expect(
            SearchSelection.words(of: "red car with Sam", selections: selections, shows: nil).map(\.kind) == [
                nil, nil, nil, .person(id: "s"),
            ])
    }

    @Test func onlyTheWordsTheModelUsedAreColored() {
        let selections = SearchSelection.read(
            "that big dinner", chips: [], remainder: "that big dinner", shows: "dinner")
        #expect(
            SearchSelection.words(of: "that big dinner", selections: selections, shows: "dinner").map(\.kind) == [
                nil, nil, .look,
            ])
    }

    @Test func onlyWordsOfOnesOwnMakeASentence() {
        func isSentence(_ text: String) -> Bool {
            let parsed = parser.parse(text)
            let selections = SearchSelection.read(text, chips: parsed.chips, remainder: parsed.remainder)
            return SearchSelection.isSentence(SearchSelection.words(of: text, selections: selections, shows: nil))
        }
        #expect(isSentence("dinner with Sam in Tokyo"))
        // Bubbles, a few words, and words nothing recognized.
        #expect(!isSentence("Sam Tokyo summer"))
        #expect(!isSentence("dinner Sam"))
        #expect(!isSentence("a red car outside"))
    }

    @Test func aChipTakesItsWordsOutWithTheirPunctuation() {
        #expect(SearchBubble.removing("last summer", from: "cake, last summer.") == "cake,")
    }
}

/// Answers when the test says so.
private final class FakeListener: SearchListener {
    var isAvailable = true
    private(set) var asked: [String] = []
    private var waiting: [Int: CheckedContinuation<SearchAnswer, Error>] = [:]

    func understand(_ words: String) async throws -> SearchAnswer {
        asked.append(words)
        let number = asked.count - 1
        return try await withCheckedThrowingContinuation { waiting[number] = $0 }
    }

    func answer(_ number: Int, time: String = "", shows: String) {
        waiting.removeValue(forKey: number)?.resume(returning: SearchAnswer(time: time, shows: shows))
    }
}

/// A server that answers at once, unless it is told to hold its answers.
private final class Server {
    struct Failure: Error {}

    private(set) var smart: [SmartSearchBody] = []
    /// How many photos a search for these words has; negative fails.
    var counts: [String: Int] = [:]
    var holds: Set<String> = []
    private var held: [CheckedContinuation<Void, Never>] = []

    func search(_ body: SmartSearchBody) async throws -> SearchAssetsPageDTO {
        smart.append(body)
        let query = body.query ?? ""
        if holds.contains(query) { await withCheckedContinuation { held.append($0) } }
        let count = counts[query] ?? 3
        guard count >= 0 else { throw Failure() }
        let items = try (0..<min(count, body.size)).map { number in
            let json =
                #"{"id":"\#(query) \#(number)","type":"IMAGE","fileCreatedAt":"2025-12-10T18:42:00.000Z"}"#
            return try ImmichCoding.decoder().decode(AssetDTO.self, from: Data(json.utf8))
        }
        return SearchAssetsPageDTO(items: items, nextCursor: nil)
    }

    func release() {
        held.forEach { $0.resume() }
        held = []
    }
}

private struct TimedOut: Error {}

private func wait(until done: () -> Bool) async throws {
    let end = ContinuousClock.now + .seconds(10)
    while !done() {
        guard ContinuousClock.now < end else { throw TimedOut() }
        try await Task.sleep(for: .milliseconds(5))
    }
}

private func settle() async throws { try await Task.sleep(for: .milliseconds(100)) }

struct SearchListeningTests {
    private let server = Server()
    private let listener = FakeListener()
    private let sentence = "that big dinner outside"

    private func model(patience: Duration = .seconds(60)) -> SearchModel {
        let server = server
        let source = SearchSource(
            smart: { try await server.search($0) },
            metadata: { _ in SearchAssetsPageDTO(items: [], nextCursor: nil) }, people: { _ in [] },
            parser: { QueryParser(people: [], cities: [], countries: []) }, remember: { _ in }, listener: listener)
        let model = SearchModel(source: source, typingPause: .zero, patience: patience)
        model.listens = true
        return model
    }

    /// A search for the sentence whose first photos are in, with the model still to answer.
    private func searched(_ model: SearchModel) async throws {
        model.text = sentence
        try await wait { !model.results.isEmpty && !model.isSearching && listener.asked.count == 1 }
    }

    @Test func theBetterSearchReplacesThePhotosAndMoreUsesItsWords() async throws {
        server.counts = ["dinner": 100]
        let model = model()
        try await searched(model)
        #expect(model.reports == 1)
        listener.answer(0, shows: "dinner")
        try await wait { !model.isListening }
        #expect(model.results.count == 100)
        #expect(model.text == sentence)
        #expect(model.currentResults.count == 100)
        #expect(model.selections.map(\.name) == ["dinner"])
        #expect(model.reports == 1)
        model.loadMore()
        try await wait { server.smart.count == 3 && !model.isSearching }
        #expect(server.smart.map(\.query) == [sentence, "dinner", "dinner"])
        #expect(server.smart.map(\.size) == [100, 100, 250])
        // Pressing Search again asks for the same, without asking the model.
        model.submit()
        try await wait { server.smart.count == 4 && !model.isSearching }
        #expect(server.smart.last?.query == "dinner")
        #expect(listener.asked.count == 1)
    }

    @Test func theChipOfTheModelTakesOutWordsThatStandApart() {
        let model = model()
        model.text = "that dinner with Sam at the beach"
        model.remove(SearchSelection(kind: .look, name: "beach dinner", phrase: "that dinner with at the beach"))
        #expect(model.text == "Sam")
    }

    @Test func theSearchDoesNotWaitForTheModel() async throws {
        let model = model()
        try await searched(model)
        #expect(model.isListening)
        #expect(server.smart.map(\.query) == [sentence])
        listener.answer(0, shows: "dinner")
    }

    @Test func anAnswerDuringTheUsualSearchIsUsedAfterIt() async throws {
        server.holds = [sentence]
        let model = model()
        model.text = sentence
        try await wait { listener.asked.count == 1 && server.smart.count == 1 }
        listener.answer(0, shows: "dinner")
        try await settle()
        #expect(server.smart.count == 1)
        server.release()
        try await wait { model.results.first?.id == "dinner 0" }
    }

    @Test func aLateAnswerChangesNothing() async throws {
        let model = model(patience: .milliseconds(20))
        try await searched(model)
        try await wait { !model.isListening }
        listener.answer(0, shows: "dinner")
        try await settle()
        #expect(server.smart.count == 1)
    }

    @Test func theSameAnswerSendsNothing() async throws {
        let model = model()
        try await searched(model)
        listener.answer(0, shows: sentence)
        try await wait { !model.isListening }
        #expect(server.smart.count == 1)
    }

    @Test func madeUpTimeWordsSendNothing() async throws {
        let model = model()
        try await searched(model)
        listener.answer(0, time: "last summer", shows: sentence)
        try await wait { !model.isListening }
        #expect(server.smart.count == 1)
        #expect(model.chips.isEmpty)
    }

    @Test func touchedPhotosStay() async throws {
        let model = model()
        try await searched(model)
        model.touched()
        listener.answer(0, shows: "dinner")
        try await settle()
        #expect(server.smart.count == 1)
        #expect(!model.isListening)
    }

    @Test func photosTouchedDuringTheBetterSearchStay() async throws {
        server.holds = ["dinner"]
        let model = model()
        try await searched(model)
        listener.answer(0, shows: "dinner")
        try await wait { server.smart.count == 2 }
        model.touched()
        #expect(!model.isSearching)
        server.release()
        try await settle()
        #expect(model.results.first?.id == "\(sentence) 0")
        #expect(model.understood == nil)
    }

    @Test func aNewLetterCancelsTheAnswer() async throws {
        let model = model()
        try await searched(model)
        model.text = "snow"
        try await wait { server.smart.count == 2 && !model.isSearching }
        listener.answer(0, shows: "dinner")
        try await settle()
        #expect(server.smart.map(\.query) == [sentence, "snow"])
        #expect(!model.isListening)
    }

    @Test(arguments: [0, -1]) func aBetterSearchWithoutPhotosKeepsTheFirstOnes(count: Int) async throws {
        server.counts = ["dinner": count]
        let model = model()
        try await searched(model)
        listener.answer(0, shows: "dinner")
        try await wait { !model.isListening }
        #expect(server.smart.count == 2)
        #expect(model.results.first?.id == "\(sentence) 0")
        #expect(model.understood == nil)
        #expect(model.error == nil)
    }

    @Test func noMatchesIsReportedOnlyOnceNothingBetterCanCome() async throws {
        server.counts = [sentence: 0]
        let model = model()
        model.text = sentence
        try await wait { model.searchedOnce && !model.isSearching }
        #expect(model.reports == 0)
        listener.answer(0, shows: "dinner")
        try await wait { !model.isListening }
        #expect(model.reports == 1)
        #expect(model.results.count == 3)
    }

    @Test func withoutTheModelTheSearchIsAsBefore() async throws {
        listener.isAvailable = false
        let model = model()
        model.text = sentence
        try await wait { model.reports == 1 }
        #expect(listener.asked.isEmpty)
        #expect(!model.isListening)
    }

    @Test func shortWordsOtherModesAndIPadAreNotAsked() async throws {
        let model = model()
        model.text = "big dinner"
        try await wait { server.smart.count == 1 }
        model.mode = .filename
        model.text = sentence
        try await settle()
        model.listens = false
        model.mode = .smart
        try await wait { server.smart.count == 2 }
        #expect(listener.asked.isEmpty)
    }
}
