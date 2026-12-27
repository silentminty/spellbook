import Foundation

/// A search that was kept: its words, and the photos it found when it last ran.
nonisolated struct KeptSearch: Codable, Hashable, Identifiable, Sendable {
    var words: String
    var mode: SearchMode
    /// The first results, best first. A few, so that another takes over when the first is deleted.
    var photos: [SearchBubble.Photo]

    var id: String { "\(mode.rawValue) \(words.lowercased())" }

    /// The words as they are kept: one space between them.
    init(words: String, mode: SearchMode, photos: [SearchBubble.Photo] = []) {
        self.words = words.split(separator: " ").joined(separator: " ")
        self.mode = mode
        self.photos = photos
    }
}

/// The searches kept on this device for one server, newest first.
@Observable final class KeptSearches {
    static let limit = 12
    static let photoCount = 3

    private(set) var all: [KeptSearch]
    private let defaults: UserDefaults
    private let key: String

    init(server: URL, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        key = "search.kept.\(server.absoluteString)"
        all = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([KeptSearch].self, from: $0) } ?? []
    }

    func isKept(_ words: String, mode: SearchMode) -> Bool {
        let id = KeptSearch(words: words, mode: mode).id
        return all.contains { $0.id == id }
    }

    /// Keeps the search, or lets go of it when it is kept already. The oldest makes room for a thirteenth.
    func toggle(_ words: String, mode: SearchMode, photos: [SearchBubble.Photo]) {
        let search = KeptSearch(words: words, mode: mode, photos: Array(photos.prefix(Self.photoCount)))
        guard !search.words.isEmpty else { return }
        if isKept(words, mode: mode) {
            remove(search)
        } else {
            all = Array(([search] + all).prefix(Self.limit))
            save()
        }
    }

    func remove(_ search: KeptSearch) {
        all.removeAll { $0.id == search.id }
        save()
    }

    /// A search ran: if it is kept, it shows what it finds now.
    func found(_ words: String, mode: SearchMode, photos: [SearchBubble.Photo]) {
        let id = KeptSearch(words: words, mode: mode).id
        let first = Array(photos.prefix(Self.photoCount))
        guard let index = all.firstIndex(where: { $0.id == id }), all[index].photos != first else { return }
        all[index].photos = first
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(all) { defaults.set(data, forKey: key) }
    }
}
