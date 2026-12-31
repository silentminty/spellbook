import Foundation

/// The looks on Search's start page (beach, dog, ...) with their photos: others every day, the ones not shown for
/// longest first. A look needs a photo that `shows` it. The searches run one at a time, and what they find is kept on
/// this device for each server.
@Observable final class SearchLooksStore {
    private let perDay: Int
    /// A day asks for no more than this, also in a library that shows few of them.
    let asksPerDay: Int
    private static let checksPerLook = 3
    /// A look without photos is asked for again after this many days.
    private static let emptyDays = 30

    private nonisolated struct Find: Codable, Sendable {
        var day: Int
        var photos: [SearchBubble.Photo]
    }

    private nonisolated struct Pick: Codable, Sendable {
        var day: Int
        var looks: [String]
    }

    private nonisolated struct State: Codable, Sendable {
        var finds: [String: Find] = [:]
        /// The day each look was last picked.
        var picked: [String: Int] = [:]
        var shown: Pick?
        /// Waits for the next time Search opens, so that nothing changes while it is in use.
        var next: Pick?
    }

    private var state: State
    @ObservationIgnored private var task: Task<Void, Never>?
    private let defaults: UserDefaults
    private let key: String
    private let today: () -> Int
    private let search: @Sendable (String) async throws -> [SearchBubble.Photo]
    private let shows: (_ look: String, _ photo: SearchBubble.Photo) async throws -> Bool

    init(
        server: URL, defaults: UserDefaults = .standard,
        perDay: Int, asksPerDay: Int,
        today: @escaping () -> Int = { LocalClock.today() },
        search: @escaping @Sendable (String) async throws -> [SearchBubble.Photo],
        shows: @escaping (_ look: String, _ photo: SearchBubble.Photo) async throws -> Bool
    ) {
        self.defaults = defaults
        self.perDay = perDay
        self.asksPerDay = asksPerDay
        key = "search.looks.daily.\(server.absoluteString)"
        self.today = today
        self.search = search
        self.shows = shows
        state = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
    }

    /// The looks to show, each with the photos that show it, best first.
    var photos: [String: [SearchBubble.Photo]] {
        Dictionary(
            uniqueKeysWithValues: (state.shown?.looks ?? []).compactMap { look in
                state.finds[look].map { (look, $0.photos) }
            })
    }

    /// Search opens: shows what was found last time, and gets today's looks ready if they aren't yet. A failed search
    /// ends the round; the next time goes on from there.
    func refresh() {
        guard task == nil else { return }
        if let next = state.next {
            state.shown = next
            state.next = nil
            save()
        }
        let day = today()
        guard state.shown?.day != day else { return }
        task = Task {
            await prepare(day)
            task = nil
        }
    }

    private func prepare(_ day: Int) async {
        var looks: [String] = []
        var asks = 0
        for look in candidates(day) where looks.count < perDay && asks < asksPerDay {
            if state.finds[look]?.day != day {
                asks += 1
                guard let photos = try? await find(look), !Task.isCancelled else { return }
                state.finds[look] = Find(day: day, photos: photos)
                save()
            }
            if state.finds[look]?.photos.isEmpty == false { looks.append(look) }
        }
        // Without any, the ones there are stay another day.
        if looks.isEmpty { looks = state.shown?.looks ?? [] }
        for look in looks { state.picked[look] = day }
        let pick = Pick(day: day, looks: looks)
        if state.shown?.looks.isEmpty == false { state.next = pick } else { state.shown = pick }
        save()
    }

    private func candidates(_ day: Int) -> [String] {
        SearchLooks.words.filter { look in
            guard let find = state.finds[look], find.photos.isEmpty else { return true }
            return LocalClock.daysBetween(find.day, day) >= Self.emptyDays
        }
        .sorted { a, b in
            let (first, second) = (state.picked[a] ?? 0, state.picked[b] ?? 0)
            return first == second ? DailyPick.rank(a, day: day) < DailyPick.rank(b, day: day) : first < second
        }
    }

    private func find(_ look: String) async throws -> [SearchBubble.Photo] {
        var out: [SearchBubble.Photo] = []
        for photo in try await search(look).prefix(Self.checksPerLook) where try await shows(look, photo) {
            out.append(photo)
        }
        return out
    }

    private func save() {
        if let data = try? JSONEncoder().encode(state) { defaults.set(data, forKey: key) }
    }

    /// Waits for the round under way, if there is one.
    func finish() async { await task?.value }

    func stop() { task?.cancel() }
}
