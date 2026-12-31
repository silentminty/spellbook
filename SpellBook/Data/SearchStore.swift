import SwiftUI

/// Search support data shared across screens: recent searches, the city/state/country vocabulary used for chip parsing,
/// and what Search's start page is made from.
@Observable final class SearchStore {
    private(set) var recents: [String] = []
    private(set) var cities: [String] = []
    private(set) var states: [String] = []
    private(set) var countries: [String] = []
    /// The cities of the states asked for so far.
    private var citiesOfState: [String: Set<String>] = [:]
    private var loadedSuggestions = false
    private let client: ImmichClient
    private let recentsKey: String
    let amount: SearchBubbles.Amount
    let looks: SearchLooksStore
    let kept: KeptSearches
    let habits: SearchHabits
    /// The start page's bubbles as they were last worked out, so they are there at once the next time.
    /// Nil until they have been.
    var bubbles: [SearchBubble]?

    static let examples = [
        "dog on the beach", "birthday cake", "snow in the mountains", "sunset over water",
        "receipts", "street food at night", "hiking trail", "a red car",
    ]

    /// `shows` says whether a photo shows a look.
    init(
        client: ImmichClient, shows: @escaping (_ look: String, _ photo: SearchBubble.Photo) async throws -> Bool
    ) {
        self.client = client
        recentsKey = "search.recents.\(client.server.absoluteString)"
        recents = UserDefaults.standard.stringArray(forKey: recentsKey) ?? []
        kept = KeptSearches(server: client.server)
        habits = SearchHabits(server: client.server)
        amount = UIDevice.current.userInterfaceIdiom == .pad ? .pad : .phone
        looks = SearchLooksStore(
            server: client.server, perDay: amount.looksPerDay, asksPerDay: amount.asksPerDay,
            search: { look in
                // A few, so that another takes over when the first is deleted.
                try await client.smartSearch(SmartSearchBody(query: look, size: 5)).items
                    .map { SearchBubble.Photo(id: $0.id, thumbhash: $0.thumbhash) }
            }, shows: shows)
    }

    func remember(_ q: String) {
        let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        recents.removeAll { $0.caseInsensitiveCompare(t) == .orderedSame }
        recents.insert(t, at: 0)
        recents = Array(recents.prefix(12))
        UserDefaults.standard.set(recents, forKey: recentsKey)
    }

    /// Also forgets what the start page has learned from the searches.
    func clearRecents() {
        recents = []
        habits.clear()
        UserDefaults.standard.removeObject(forKey: recentsKey)
    }

    func loadSuggestions() async {
        guard !loadedSuggestions else { return }
        loadedSuggestions = true
        async let c = try? client.suggestions("city")
        async let k = try? client.suggestions("country")
        async let s = try? client.suggestions("state")
        let (cs, ks, ss) = await (c, k, s)
        states = (ss ?? []).filter { !$0.isEmpty }
        cities = (cs ?? []).filter { !$0.isEmpty }
        countries = (ks ?? []).filter { !$0.isEmpty }
    }

    /// The state's cities in the library: a photo in the library index knows its city, but not its state. Nil when the
    /// server doesn't answer.
    func cities(ofState state: String) async -> Set<String>? {
        if let known = citiesOfState[state] { return known }
        guard let found = try? await client.suggestions("city", state: state) else { return nil }
        citiesOfState[state] = Set(found)
        return citiesOfState[state]
    }
}
