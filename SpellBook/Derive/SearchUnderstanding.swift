import Foundation

/// The two texts the on-device model answers with, as it gave them.
nonisolated struct SearchAnswer: Equatable, Sendable {
    /// The words about time, copied from the query.
    var time: String
    /// What the photo shows.
    var shows: String
}

/// A better search, made of the model's answer. The app has checked it: the model only handles words, and never
/// decides who, where or when.
nonisolated struct SearchUnderstanding: Equatable, Sendable {
    /// Time words the app knows, on top of what the parser had recognized.
    var times: [SearchChip]
    /// The words that were left over, without those time words.
    var remainder: String
    /// What the photo shows, in place of `remainder` for Smart search. Nil leaves the words as they are.
    var shows: String?

    /// The words for Smart search.
    var query: String { shows ?? remainder }

    private static let wordsToAsk = 3
    private static let showsLimit = 4

    /// Whether what the parser left over is long enough to ask about.
    static func isWorthAsking(_ remainder: String) -> Bool {
        bare(remainder).filter { !$0.isEmpty }.count >= wordsToAsk
    }

    /// Nil when the answer would search for the same. `remainder` is what the model was given, `chips` what the parser
    /// had recognized, and `parser` judges the time words.
    static func check(
        _ answer: SearchAnswer, remainder: String, chips: [SearchChip], parser: QueryParser
    ) -> SearchUnderstanding? {
        var rest = remainder.split(separator: " ").map(String.init)

        // Time words: copied from the query, and known to the app's own rules.
        var times: [SearchChip] = []
        let said = bare(answer.time).filter { !$0.isEmpty }
        if !said.isEmpty, position(of: said, in: bare(rest)) != nil {
            let found = parser.parse(said.joined(separator: " ")).chips
            times = found.filter { chip in
                switch chip.kind {
                case .date, .everyYear: !chips.contains { $0.id == chip.id }
                default: false
                }
            }
            for chip in times { remove(bare(chip.phrase), from: &rest) { bare($0) } }
        }

        // What the photo shows, without the names, places and times that are already filters.
        var shown = bare(answer.shows).filter { !$0.isEmpty }
        for chip in chips + times {
            remove(bare(chip.phrase).map(singular), from: &shown) { $0.map(singular) }
        }
        let left = bare(rest).filter { !$0.isEmpty }
        let isUsable = !left.isEmpty && (1...showsLimit).contains(shown.count) && shown != left
        let shows = isUsable ? shown.joined(separator: " ") : nil

        guard !times.isEmpty || shows != nil else { return nil }
        let words = rest.filter { !QueryParser.bare($0).isEmpty }.joined(separator: " ")
        return SearchUnderstanding(times: times, remainder: words, shows: shows)
    }

    private static func bare(_ text: String) -> [String] {
        bare(text.split(separator: " ").map(String.init))
    }

    private static func bare(_ words: [String]) -> [String] { words.map(QueryParser.bare) }

    /// "Maya's" is Maya, too.
    private static func singular(_ word: String) -> String {
        word.hasSuffix("'s") || word.hasSuffix("’s") ? String(word.dropLast(2)) : word
    }

    private static func position(of run: [String], in words: [String]) -> Int? {
        guard !run.isEmpty, words.count >= run.count else { return nil }
        return (0...(words.count - run.count)).first { Array(words[$0..<($0 + run.count)]) == run }
    }

    /// Takes every run of words that reads `phrase` out of `words`, comparing them as `read` gives them.
    private static func remove(_ phrase: [String], from words: inout [String], read: ([String]) -> [String]) {
        while let start = position(of: phrase, in: read(words)) { words.removeSubrange(start..<(start + phrase.count)) }
    }
}
