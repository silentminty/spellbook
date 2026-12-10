import SwiftUI

enum SearchMode: String, CaseIterable, Identifiable {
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

@Observable final class SearchModel {
    var text = "" { didSet { if text != oldValue { reparse(); schedule() } } }
    var mode: SearchMode = .smart { didSet { if mode != oldValue { schedule(immediate: true) } } }
    private(set) var chips: [SearchChip] = []
    private(set) var remainder = ""
    private(set) var results: [Asset] = []
    private(set) var faces: [(id: String, name: String, count: Int)] = []
    private(set) var isSearching = false
    private(set) var canLoadMore = false
    private(set) var error: String?
    private(set) var searchedOnce = false
    /// Changes on each new result set (restarts bloom staggering).
    private(set) var generation = 0

    private let session: Session
    private var task: Task<Void, Never>?
    private var cursor: String?
    private var smartSize = 100

    init(session: Session) { self.session = session }

    var hasQuery: Bool { !text.trimmingCharacters(in: .whitespaces).isEmpty }

    private var parser: QueryParser {
        QueryParser(people: session.people.named.map { ($0.id, $0.name) },
                    cities: session.search.cities, countries: session.search.countries)
    }

    private func reparse() {
        guard mode == .smart else { chips = []; remainder = text; return }
        let r = parser.parse(text)
        if r.chips.map(\.id) != chips.map(\.id) { withAnimation(Motion.spring) { chips = r.chips } }
        remainder = r.remainder
    }

    func removeChip(_ c: SearchChip) {
        if let r = text.range(of: c.phrase, options: .caseInsensitive) { text.removeSubrange(r) }
        text = text.split(separator: " ").joined(separator: " ")
    }

    func addPerson(_ name: String) {
        guard !text.localizedCaseInsensitiveContains(name) else { return }
        text = (text.isEmpty ? name : "\(text) \(name)")
    }

    func schedule(immediate: Bool = false) {
        task?.cancel()
        guard hasQuery else {
            results = []; faces = []; isSearching = false; error = nil; searchedOnce = false
            return
        }
        task = Task {
            if !immediate { try? await Task.sleep(for: .milliseconds(450)) }
            guard !Task.isCancelled else { return }
            await run(reset: true)
        }
    }

    func submit() {
        session.search.remember(text)
        schedule(immediate: true)
    }

    func loadMore() {
        guard canLoadMore, !isSearching else { return }
        task = Task { await run(reset: false) }
    }

    private var filter: SearchFilterDTO {
        var f = SearchFilterDTO()
        let people = chips.compactMap { if case .person(let id) = $0.kind { id } else { nil } }
        if !people.isEmpty { f.personIds = .init(all: people) }
        for c in chips {
            switch c.kind {
            case .city: f.city = .init(eq: c.label)
            case .country: f.country = .init(eq: c.label)
            case .date(let gte, let lt): f.takenAt = .init(gte: gte, lt: lt)
            case .type(let t): f.type = .init(eq: t)
            case .person: break
            }
        }
        let q = remainder.trimmingCharacters(in: .whitespaces)
        switch mode {
        case .smart: break
        case .filename: if !q.isEmpty { f.originalFileName = .init(like: q) }
        case .description: if !q.isEmpty { f.description = .init(like: q) }
        case .ocr: if !q.isEmpty { f.ocr = .init(matches: q) }
        }
        return f
    }

    private func run(reset: Bool) async {
        isSearching = true
        error = nil
        defer { isSearching = false }
        if reset { cursor = nil; smartSize = 100 }
        let client = session.client
        let q = remainder.trimmingCharacters(in: .whitespaces)
        let filter = self.filter
        do {
            var page: [Asset]
            if mode == .smart && !q.isEmpty {
                // 3.4.2 smart search (filter shape) has no cursor; grow `size` to page.
                let size = reset ? 100 : min(1000, smartSize + 150)
                smartSize = size
                let r = try await client.smartSearch(SmartSearchBody(query: q, size: size, filter: filter.isEmpty ? nil : filter))
                page = r.items.map(Asset.init(dto:))
                canLoadMore = r.items.count >= size && size < 1000
                if !reset {
                    let have = Set(results.map(\.id))
                    page = page.filter { !have.contains($0.id) }
                }
            } else {
                guard !filter.isEmpty else { results = []; canLoadMore = false; return }
                let r = try await client.metadataSearch(MetadataSearchBody(filter: filter, size: 100, cursor: reset ? nil : cursor,
                                                                           orderBy: SearchOrderDTO(field: "fileCreatedAt", direction: "desc")))
                page = r.items.map(Asset.init(dto:))
                cursor = r.nextCursor
                canLoadMore = r.nextCursor != nil
            }
            guard !Task.isCancelled else { return }
            if reset {
                generation += 1
                results = page
                searchedOnce = true
                Task { await loadFaces() }
            } else {
                results.append(contentsOf: page)
            }
        } catch ImmichError.cancelled {
        } catch {
            guard !Task.isCancelled else { return }
            self.error = AssetActions.describe(error)
        }
    }

    /// "In these": people recognised across the top results.
    private func loadFaces() async {
        let top = Array(results.prefix(16))
        let client = session.client
        var counts: [String: (name: String, count: Int)] = [:]
        await withTaskGroup(of: [PersonDTO].self) { g in
            for a in top { g.addTask { (try? await client.asset(a.id))?.people ?? [] } }
            for await people in g {
                for p in people where !p.name.isEmpty {
                    counts[p.id, default: (p.name, 0)].count += 1
                }
            }
        }
        guard !Task.isCancelled else { return }
        withAnimation(Motion.spring) {
            faces = counts.map { (id: $0.key, name: $0.value.name, count: $0.value.count) }.sorted { $0.count > $1.count }
        }
    }
}
