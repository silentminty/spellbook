import SwiftUI

/// Search support data shared across screens: recent searches, the city/country vocabulary used for chip parsing,
/// and what Search's start page is made from.
@Observable final class SearchStore {
    private(set) var recents: [String] = []
    private(set) var cities: [String] = []
    private(set) var countries: [String] = []
    private var loadedSuggestions = false
    private let client: ImmichClient
    private let recentsKey: String
    let looks: SearchLooksStore
    let kept: KeptSearches
    /// The start page's bubbles as they were last worked out, so they are there at once the next time.
    /// Nil until they have been.
    var bubbles: [SearchBubble]?

    static let examples = [
        "dog on the beach", "birthday cake", "snow in the mountains", "sunset over water",
        "receipts", "street food at night", "hiking trail", "a red car",
    ]

    init(client: ImmichClient) {
        self.client = client
        recentsKey = "search.recents.\(client.server.absoluteString)"
        recents = UserDefaults.standard.stringArray(forKey: recentsKey) ?? []
        kept = KeptSearches(server: client.server)
        looks = SearchLooksStore(server: client.server) { look in
            // A few, so that another takes over when the first is deleted.
            try await client.smartSearch(SmartSearchBody(query: look, size: 5)).items
                .map { SearchBubble.Photo(id: $0.id, thumbhash: $0.thumbhash) }
        }
    }

    func remember(_ q: String) {
        let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        recents.removeAll { $0.caseInsensitiveCompare(t) == .orderedSame }
        recents.insert(t, at: 0)
        recents = Array(recents.prefix(12))
        UserDefaults.standard.set(recents, forKey: recentsKey)
    }

    func clearRecents() {
        recents = []
        UserDefaults.standard.removeObject(forKey: recentsKey)
    }

    func loadSuggestions() async {
        guard !loadedSuggestions else { return }
        loadedSuggestions = true
        async let c = try? client.suggestions("city")
        async let k = try? client.suggestions("country")
        let (cs, ks) = await (c, k)
        cities = (cs ?? []).filter { !$0.isEmpty }
        countries = (ks ?? []).filter { !$0.isEmpty }
    }
}
