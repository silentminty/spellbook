import Foundation

/// The photos in the bubbles of the looks (beach, snow, ...): one small smart search each, once a day, one at a time.
/// The answers are kept on this device for each server.
@Observable final class SearchLooksStore {
    private nonisolated struct Answer: Codable, Sendable {
        var day: Int
        var photos: [SearchBubble.Photo]
    }

    private var answers: [String: Answer]
    @ObservationIgnored private var task: Task<Void, Never>?
    private let defaults: UserDefaults
    private let key: String
    private let today: () -> Int
    private let search: @Sendable (String) async throws -> [SearchBubble.Photo]

    init(
        server: URL, defaults: UserDefaults = .standard,
        today: @escaping () -> Int = { LocalClock.dayKey(Date()) },
        search: @escaping @Sendable (String) async throws -> [SearchBubble.Photo]
    ) {
        self.defaults = defaults
        key = "search.looks.\(server.absoluteString)"
        self.today = today
        self.search = search
        answers =
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([String: Answer].self, from: $0) } ?? [:]
    }

    /// What each look found, best first. Yesterday's stays until today's is here.
    var photos: [String: [SearchBubble.Photo]] { answers.mapValues(\.photos) }

    /// Asks for the looks not asked today. A failed search ends the round; the rest are asked next time.
    func refresh() {
        guard task == nil else { return }
        let day = today()
        let due = SearchBubbles.looks.filter { answers[$0]?.day != day }
        guard !due.isEmpty else { return }
        task = Task {
            for look in due {
                guard let found = try? await search(look), !Task.isCancelled else { break }
                answers[look] = Answer(day: day, photos: found)
                if let data = try? JSONEncoder().encode(answers) { defaults.set(data, forKey: key) }
            }
            task = nil
        }
    }

    /// Waits for the round under way, if there is one.
    func finish() async { await task?.value }

    func stop() { task?.cancel() }
}
