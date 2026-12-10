import SwiftUI

/// Search support data shared across screens: recent searches and the
/// city/country vocabulary used for chip parsing.
@Observable final class SearchStore {
    private(set) var recents: [String] = []
    private(set) var cities: [String] = []
    private(set) var countries: [String] = []
    private var loadedSuggestions = false
    private let client: ImmichClient
    private let recentsKey: String

    static let examples = [
        "dog on the beach", "birthday cake", "snow in the mountains", "sunset over water",
        "receipts", "street food at night", "hiking trail", "a red car",
    ]

    init(client: ImmichClient) {
        self.client = client
        recentsKey = "search.recents.\(client.server.absoluteString)"
        recents = UserDefaults.standard.stringArray(forKey: recentsKey) ?? []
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
