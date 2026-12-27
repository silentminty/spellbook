import Foundation

/// Who, where or what was searched for, and on which days.
nonisolated struct SearchHabit: Codable, Equatable, Sendable {
    enum Term: Codable, Hashable, Sendable {
        case person(id: String)
        case city(String)
        /// One word that is no name, place or time, such as "dog".
        case word(String)
    }

    var term: Term
    /// Day keys, oldest first.
    var days: [Int]
    /// The photo opened last from such a search.
    var photo: SearchBubble.Photo?
}

/// What Search is used for, for its start page. A search counts once a photo is opened from it, or it is kept, so words
/// half typed don't. Kept on this device for one server, never sent, and gone with the recent searches.
@Observable final class SearchHabits {
    /// What the start page goes by. Only the days before today count, so that it stays as it is all day.
    nonisolated struct Summary: Equatable, Sendable {
        /// Searched for on several days lately, the most often first.
        var often: [SearchHabit] = []
        /// Everything that was searched for in the last `keptDays` days.
        var recent: Set<SearchHabit.Term> = []
    }

    static let keptDays = 60
    private static let oftenDays = 30
    private static let limit = 100

    private var all: [SearchHabit]
    private let defaults: UserDefaults
    private let key: String

    init(server: URL, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        key = "search.habits.\(server.absoluteString)"
        all = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([SearchHabit].self, from: $0) } ?? []
    }

    func record(_ terms: [SearchHabit.Term], photo: SearchBubble.Photo?, day: Int = LocalClock.today()) {
        guard !terms.isEmpty else { return }
        for term in terms {
            var habit = SearchHabit(term: term, days: [])
            if let index = all.firstIndex(where: { $0.term == term }) { habit = all.remove(at: index) }
            if habit.days.last != day { habit.days.append(day) }
            habit.photo = photo ?? habit.photo
            all.append(habit)
        }
        for index in all.indices { all[index].days.removeAll { LocalClock.daysBetween($0, day) > Self.keptDays } }
        // The one used last stands last.
        all = Array(all.filter { !$0.days.isEmpty }.suffix(Self.limit))
        save()
    }

    func summary(day: Int = LocalClock.today()) -> Summary {
        var out = Summary()
        var counts: [(habit: SearchHabit, count: Int)] = []
        for habit in all {
            let ages = habit.days.map { LocalClock.daysBetween($0, day) }.filter { $0 > 0 }
            if ages.contains(where: { $0 <= Self.keptDays }) { out.recent.insert(habit.term) }
            let count = ages.count { $0 <= Self.oftenDays }
            if count >= 2 { counts.append((habit, count)) }
        }
        out.often = counts.sorted {
            ($0.count, $0.habit.days.last ?? 0) > ($1.count, $1.habit.days.last ?? 0)
        }.map(\.habit)
        return out
    }

    func clear() {
        all = []
        defaults.removeObject(forKey: key)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(all) { defaults.set(data, forKey: key) }
    }
}

extension SearchHabit.Term {
    /// What a search is about. `remainder` is what the parser left over.
    nonisolated static func terms(chips: [SearchChip], remainder: String) -> [SearchHabit.Term] {
        var out = chips.compactMap { chip -> SearchHabit.Term? in
            switch chip.kind {
            case .person(let id): .person(id: id)
            case .city: .city(chip.label)
            default: nil
            }
        }
        let word = QueryParser.bare(remainder.trimmingCharacters(in: .whitespaces))
        if word.count > 2, word.allSatisfy(\.isLetter) { out.append(.word(word)) }
        return out
    }
}
