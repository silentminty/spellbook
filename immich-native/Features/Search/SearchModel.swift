import SwiftUI

nonisolated enum SearchMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case smart, filename, description, ocr
    var id: String { rawValue }
    var title: String {
        switch self {
        case .smart: "Smart"
        case .filename: "Filename"
        case .description: "Description"
        case .ocr: "Text in photo"
        }
    }
    var icon: String {
        switch self {
        case .smart: "sparkles"
        case .filename: "doc.text"
        case .description: "text.quote"
        case .ocr: "text.viewfinder"
        }
    }
    var prompt: String {
        switch self {
        case .smart: "Search by meaning, people, places, dates"
        case .filename: "IMG_2041"
        case .description: "Words in descriptions"
        case .ocr: "Text that appears in photos"
        }
    }
}

/// What `SearchModel` asks for. Tests answer in the server's place.
struct SearchSource {
    var smart: @Sendable (SmartSearchBody) async throws -> SearchAssetsPageDTO
    var metadata: @Sendable (MetadataSearchBody) async throws -> SearchAssetsPageDTO
    var people: @Sendable (_ assetID: String) async -> [PersonDTO]
    var parser: () -> QueryParser
    /// The cities of a state; nil when they can't be had now.
    var cities: (_ state: String) async -> Set<String>? = { _ in nil }
    var remember: (String) -> Void
    /// A search has its first results.
    var found: (_ words: String, _ mode: SearchMode, _ results: [Asset]) -> Void = { _, _, _ in }
    var used: (_ terms: [SearchHabit.Term], _ photo: SearchBubble.Photo?) -> Void = { _, _ in }
    /// The on-device model; nil asks nothing.
    var listener: (any SearchListener)? = nil
}

extension SearchSource {
    init(session: Session) {
        let client = session.client
        self.init(
            smart: { try await client.smartSearch($0) },
            metadata: { try await client.metadataSearch($0) },
            people: { (try? await client.asset($0))?.people ?? [] },
            parser: {
                QueryParser(
                    people: session.people.named.map { ($0.id, $0.name) },
                    cities: session.search.cities, countries: session.search.countries, states: session.search.states,
                    firstYear: session.timeline.buckets.lazy.filter { $0.count > 0 }.map(\.year).min())
            },
            cities: { await session.search.cities(ofState: $0) },
            remember: { session.search.remember($0) },
            found: { session.search.kept.found($0, mode: $1, photos: $2.map(SearchBubble.Photo.init(asset:))) },
            used: { session.search.habits.record($0, photo: $1) },
            listener: AppleSearchListener())
    }
}

@Observable final class SearchModel {
    var text = "" {
        didSet {
            guard text != oldValue else { return }
            reparse()
            schedule()
        }
    }
    /// Goes up when words are typed or picked as a whole, or are about to be edited: the photos are then wanted at full
    /// height, not below the bubbles.
    private(set) var openings = 0
    var mode: SearchMode = .smart {
        didSet {
            guard mode != oldValue else { return }
            // Only Smart search takes people, places and dates out of the text.
            reparse()
            schedule(immediate: true)
        }
    }
    private(set) var chips: [SearchChip] = []
    private(set) var remainder = ""
    /// What the model made of `text`, once the photos on screen are its search. `chips` and `remainder` then include
    /// it; `text` stays what was typed.
    private(set) var understood: SearchUnderstanding?
    /// The model is being asked, or its better search is running.
    private(set) var isListening = false
    /// Goes up once for each search, when the number of its photos is known. A better search doesn't count again.
    private(set) var reports = 0
    /// Whether to ask the model at all: only iPhone's Search does.
    @ObservationIgnored var listens = false
    /// The search without its year: its words and what they ask for. The year strip counts with it.
    private(set) var yearless: (words: String, chips: [SearchChip]) = ("", [])
    /// The photos in the order of their dates, in place of the server's.
    var newestFirst = false
    private(set) var results: [Asset] = []
    private(set) var faces: [(id: String, name: String, count: Int)] = []
    private(set) var isSearching = false
    private(set) var canLoadMore = false
    private(set) var error: String?
    private(set) var searchedOnce = false
    /// Changes on each new result set (restarts bloom staggering).
    private(set) var generation = 0
    /// What the results were asked with.
    private var answered: (text: String, mode: SearchMode)?
    /// The bubbles that go with the selection.
    let following = SearchFollowing()
    /// What stands above the photos for one person or one city.
    let shaping = SearchShaping()

    /// The cities of the states searched for, in small letters.
    private var stateCities: [String: Set<String>] = [:]
    @ObservationIgnored private var learning: Set<String> = []

    private let source: SearchSource
    private let typingPause: Duration
    /// How long an answer of the model is waited for.
    private let patience: Duration
    /// The search or the "more" that is waiting or running; nil when nothing is. There is only ever one.
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var cursor: String?
    @ObservationIgnored private var smartSize = 0
    /// Waits for the model, and then runs the better search.
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private var deadline: Task<Void, Never>?
    @ObservationIgnored private var isReported = true

    init(source: SearchSource, typingPause: Duration = .milliseconds(450), patience: Duration = .seconds(2.5)) {
        self.source = source
        self.typingPause = typingPause
        self.patience = patience
    }

    convenience init(session: Session) { self.init(source: SearchSource(session: session)) }

    var hasQuery: Bool { !text.trimmingCharacters(in: .whitespaces).isEmpty }

    /// The results, when they are the answer to what is searched for now.
    var currentResults: [Asset] { answered.map { $0 == (text, mode) } == true ? results : [] }

    /// The words that are not filters, as the server gets them.
    private var words: String { (understood?.query ?? remainder).trimmingCharacters(in: .whitespaces) }

    /// With words for the server it answers with the best first; without, the newest come first anyway.
    var canSortNewest: Bool { mode == .smart && !words.isEmpty }

    /// What is searched for, as the chips and the titles name it.
    var selections: [SearchSelection] {
        SearchSelection.read(text, chips: chips, remainder: remainder, shows: understood?.shows)
    }

    /// The words as they were typed, with what each was recognized as.
    var spoken: [SearchSelection.Word] {
        SearchSelection.words(of: text, selections: selections, shows: understood?.shows)
    }

    /// The search as a sentence, for showing it large; nil when it is only a few names or words.
    var sentence: [SearchSelection.Word]? {
        guard mode == .smart else { return nil }
        let words = spoken
        return SearchSelection.isSentence(words) ? words : nil
    }

    /// The results in the order they are shown. Newest sorts only what has been loaded.
    var shownResults: [Asset] {
        guard newestFirst && canSortNewest else { return results }
        return results.sorted { ($1.fileCreatedAt, $1.id) < ($0.fileCreatedAt, $0.id) }
    }

    /// The year the search asks for.
    var selectedYear: Int? { SearchShape.year(in: chips) }

    /// Puts the year in the words, in place of any there.
    func pick(year: Int) {
        text = SearchShape.words(adding: year, to: yearless.words, chips: yearless.chips)
    }

    /// What can be counted of the search, for the bubbles that go with it.
    var countable: SearchFollowUps.Selection? { SearchFollowUps.Selection(chips: chips, stateCities: stateCities) }

    /// The same, for the search without its year.
    var countableYearless: SearchFollowUps.Selection? {
        SearchFollowUps.Selection(chips: yearless.chips, stateCities: stateCities)
    }

    /// Asks for the cities of a state in the search: its photos can then be counted and put on the map. The search
    /// itself doesn't need them.
    private func learnStates() {
        for chip in chips where chip.kind == .state && stateCities[chip.label] == nil {
            guard learning.insert(chip.label).inserted else { continue }
            Task {
                let found = await source.cities(chip.label)
                learning.remove(chip.label)
                if let found { stateCities[chip.label] = Set(found.map { $0.lowercased() }) }
            }
        }
    }

    /// Runs a kept search again.
    func open(_ kept: KeptSearch) {
        mode = kept.mode
        type(kept.words)
        submit()
    }

    private func reparse() {
        understood = nil
        guard mode == .smart else { chips = []; remainder = text; yearless = ("", []); return }
        let parser = source.parser()
        let r = parser.parse(text)
        let words = SearchShape.words(withoutYearIn: text, chips: r.chips)
        yearless = (words, words == text ? r.chips : parser.parse(words).chips)
        if r.chips.map(\.id) != chips.map(\.id) { withAnimation(Motion.spring) { chips = r.chips } }
        remainder = r.remainder
        learnStates()
    }

    /// What the field does when its text is edited.
    func type(_ newText: String) {
        guard newText != text else { return }
        text = newText
        if hasQuery { openings += 1 }
    }

    /// The field was tapped with words in it: they are about to be edited.
    func startEditing() {
        if hasQuery { openings += 1 }
    }

    /// The words that select this bubble, or nil when it isn't selected.
    private func phrase(of bubble: SearchBubble) -> String? { bubble.phrase(in: chips, remainder: remainder) }

    func isSelected(_ bubble: SearchBubble) -> Bool { phrase(of: bubble) != nil }

    /// Adds the bubble's words to the search, or takes them out. The search starts after the typing pause, so several
    /// quick taps make one search.
    func toggle(_ bubble: SearchBubble) {
        // A bubble's words say who, where, when or what: only Smart search understands them.
        mode = .smart
        if let phrase = phrase(of: bubble) {
            text = SearchBubble.removing(phrase, from: text)
        } else {
            text = (text.split(separator: " ").map(String.init) + [bubble.words]).joined(separator: " ")
        }
    }

    func removeChip(_ c: SearchChip) {
        text = SearchBubble.removing(c.phrase, from: text)
    }

    /// What the × on a selection's chip does.
    func remove(_ selection: SearchSelection) {
        // The words no chip took may stand apart in the text, so they go one by one. The model may have named them.
        let areLeftOver = selection.kind == .text || selection.kind == .look
        let phrases = areLeftOver ? selection.phrase.split(separator: " ").map(String.init) : [selection.phrase]
        text = phrases.reduce(text) { SearchBubble.removing($1, from: $0) }
    }

    func addPerson(_ name: String) {
        guard !text.localizedCaseInsensitiveContains(name) else { return }
        text = (text.isEmpty ? name : "\(text) \(name)")
    }

    func schedule(immediate: Bool = false) {
        task?.cancel()
        task = nil
        isSearching = false
        // A search that is replaced has nothing left to report.
        isReported = true
        stopListening()
        guard hasQuery else {
            results = []
            faces = []
            error = nil
            searchedOnce = false
            return
        }
        if immediate { return start(reset: true) }
        task = Task {
            do { try await Task.sleep(for: typingPause) } catch { return }
            start(reset: true)
        }
    }

    func submit() {
        source.remember(text)
        if hasQuery { openings += 1 }
        schedule(immediate: true)
    }

    /// Asks again after a failure, and leaves the page where it is.
    func retry() { schedule(immediate: true) }

    /// Asks for the results after the last one. Does nothing while another request waits or runs, so it is safe to
    /// call more than once.
    func loadMore() {
        guard canLoadMore, task == nil else { return }
        start(reset: false)
    }

    /// The search was of use: one of its photos was opened, or it was kept. The start page learns from it.
    func wasUseful(photo: Asset?) {
        guard mode == .smart else { return }
        source.used(
            SearchHabit.Term.terms(chips: chips, remainder: remainder), photo.map(SearchBubble.Photo.init(asset:)))
    }

    /// The photos have been touched: the ones on screen stay.
    func touched() { stopListening() }

    /// `isSearching` and `task` are set here and not in the task, which starts later: until then a second call would
    /// not know about the first.
    private func start(reset: Bool) {
        isSearching = true
        error = nil
        let search = Task {
            await run(reset: reset)
            // A canceled request no longer owns these: a newer one may be running.
            guard !Task.isCancelled else { return }
            isSearching = false
            task = nil
        }
        task = search
        if reset {
            isReported = false
            listen(after: search)
        }
    }

    /// Asks the model about the words that were left over, while the usual search runs. It never waits for this.
    private func listen(after usual: Task<Void, Never>) {
        stopListening()
        let words = remainder
        let recognized = chips
        guard listens, mode == .smart, understood == nil, let listener = source.listener, listener.isAvailable,
            SearchUnderstanding.isWorthAsking(words)
        else { return }
        let parser = source.parser()
        isListening = true
        let deadline = Task {
            do { try await Task.sleep(for: patience) } catch { return }
            stopListening()
        }
        self.deadline = deadline
        asking = Task {
            // No answer, or a refused one, changes nothing.
            let answer = try? await listener.understand(words)
            guard !Task.isCancelled else { return }
            deadline.cancel()
            if let answer,
                let better = SearchUnderstanding.check(answer, remainder: words, chips: recognized, parser: parser)
            {
                await usual.value
                await improve(with: better)
            }
            guard !Task.isCancelled else { return }
            stopListening()
        }
    }

    private func stopListening() {
        deadline?.cancel()
        deadline = nil
        guard let asking else { return }
        // The better search may be the request that is running.
        if task == asking {
            task = nil
            isSearching = false
        }
        asking.cancel()
        self.asking = nil
        isListening = false
        report()
    }

    /// Replaces the photos with those of the better search. If it fails or finds nothing, the first ones stay.
    private func improve(with better: SearchUnderstanding) async {
        // Only over an answer to this very search, and never beside another request.
        guard !Task.isCancelled, task == nil, error == nil, let answered, answered == (text, mode) else { return }
        task = asking
        isSearching = true
        let page = try? await fetch(words: better.query, chips: chips + better.times, reset: true)
        guard !Task.isCancelled else { return }
        task = nil
        isSearching = false
        guard let page, !page.assets.isEmpty else { return }
        understood = better
        remainder = better.remainder
        if !better.times.isEmpty {
            withAnimation(Motion.spring) { chips += better.times }
            let undated = chips.filter { if case .date = $0.kind { false } else { true } }
            yearless = (SearchShape.words(withoutYearIn: text, chips: chips), undated)
        }
        show(page)
    }

    private func filter(chips: [SearchChip], words q: String) -> SearchFilterDTO {
        var f = SearchFilterDTO()
        let people = chips.compactMap { if case .person(let id) = $0.kind { id } else { nil } }
        if !people.isEmpty { f.personIds = .init(all: people) }
        // Seasons, months and Christmas without a year: any one of them in any year.
        var anyOf: [Range<Date>] = []
        for c in chips {
            switch c.kind {
            case .city: f.city = .init(eq: c.label)
            case .state: f.state = .init(eq: c.label)
            case .country: f.country = .init(eq: c.label)
            case .date(let gte, let lt): f.takenAt = .init(gte: gte, lt: lt)
            case .everyYear(let ranges): anyOf += ranges
            case .type(let t): f.type = .init(eq: t)
            case .person: break
            }
        }
        if !anyOf.isEmpty {
            f.or = anyOf.map { SearchFilterDTO(takenAt: .init(gte: $0.lowerBound, lt: $0.upperBound)) }
        }
        switch mode {
        case .smart: break
        case .filename: if !q.isEmpty { f.originalFileName = .init(like: q) }
        case .description: if !q.isEmpty { f.description = .init(like: q) }
        case .ocr: if !q.isEmpty { f.ocr = .init(matches: q) }
        }
        return f
    }

    /// One answer of the server, and how to ask for what comes after it.
    private struct Page {
        var assets: [Asset]
        var cursor: String?
        var smartSize = 0
        var hasMore: Bool
    }

    /// Nil when there is nothing to ask for.
    private func fetch(words q: String, chips: [SearchChip], reset: Bool) async throws -> Page? {
        let filter = filter(chips: chips, words: q)
        if mode == .smart && !q.isEmpty {
            // 3.4.2 smart search (filter shape) has no cursor; grow `size` to page.
            let size = reset ? 100 : min(1000, smartSize + 150)
            let r = try await source.smart(SmartSearchBody(query: q, size: size, filter: filter.isEmpty ? nil : filter))
            return Page(
                assets: r.items.map(Asset.init(dto:)), smartSize: size, hasMore: r.items.count >= size && size < 1000)
        }
        guard !filter.isEmpty else { return nil }
        let r = try await source.metadata(
            MetadataSearchBody(
                filter: filter, size: 100, cursor: reset ? nil : cursor,
                orderBy: SearchOrderDTO(field: "fileCreatedAt", direction: "desc")))
        return Page(assets: r.items.map(Asset.init(dto:)), cursor: r.nextCursor, hasMore: r.nextCursor != nil)
    }

    private func run(reset: Bool) async {
        do {
            let page = try await fetch(words: words, chips: chips, reset: reset)
            guard !Task.isCancelled else { return }
            guard let page else {
                results = []
                canLoadMore = false
                return
            }
            if reset {
                show(page)
            } else {
                smartSize = page.smartSize
                cursor = page.cursor
                canLoadMore = page.hasMore
                // Smart search answers with everything up to its size again.
                let have = Set(results.map(\.id))
                results.append(
                    contentsOf: page.smartSize > 0 ? page.assets.filter { !have.contains($0.id) } : page.assets)
            }
        } catch ImmichError.canceled {
        } catch {
            guard !Task.isCancelled else { return }
            // The results still shown belong to an earlier search, so there is no more of them to ask for.
            if reset { canLoadMore = false }
            self.error = AssetActions.describe(error)
        }
    }

    /// Puts a new set of results on the page.
    private func show(_ page: Page) {
        smartSize = page.smartSize
        cursor = page.cursor
        canLoadMore = page.hasMore
        generation += 1
        results = page.assets
        searchedOnce = true
        answered = (text, mode)
        source.found(text, mode, page.assets)
        report()
        Task { await loadFaces() }
    }

    /// Counts a search as reported once its number of photos is known. "None" isn't known while a better search may
    /// still come.
    private func report() {
        guard !isReported, error == nil, let answered, answered == (text, mode), !(results.isEmpty && isListening)
        else { return }
        isReported = true
        reports += 1
    }

    /// "In these": people recognized across the top results.
    private func loadFaces() async {
        let top = Array(results.prefix(16))
        let shown = generation
        let people = source.people
        var counts: [String: (name: String, count: Int)] = [:]
        await withTaskGroup(of: [PersonDTO].self) { g in
            for a in top { g.addTask { await people(a.id) } }
            for await found in g {
                for p in found where !p.name.isEmpty {
                    counts[p.id, default: (p.name, 0)].count += 1
                }
            }
        }
        // Newer results have their own faces.
        guard shown == generation, hasQuery else { return }
        withAnimation(Motion.spring) {
            faces = counts.map { (id: $0.key, name: $0.value.name, count: $0.value.count) }.sorted {
                $0.count > $1.count
            }
        }
    }
}
