import CoreGraphics
import Foundation

/// Where Search's sheet of photos stands. The page is one scroll view: at offset 0 the sheet covers the lower
/// part of the screen, at `full` the photos have the page, and further on they scroll.
nonisolated struct SearchSheet: Equatable, Sendable {
    /// The page's height inside the safe area, without the keyboard.
    var page: CGFloat = 0
    /// The safe area above and below it.
    var topInset: CGFloat = 0
    var bottomInset: CGFloat = 0
    /// The title above the scroll view.
    var header: CGFloat = 0
    /// The sheet's own title, with its grabber.
    var title: CGFloat = 74
    var width: CGFloat = 0

    var screen: CGFloat { page + topInset + bottomInset }

    /// The bubbles' height while the sheet covers the lower 40% of the screen.
    var bubbles: CGFloat { max(220, screen * 0.6 - topInset - header) }

    /// The offset at which the photos have the page: the bubbles and the sheet's title have left it.
    var full: CGFloat { bubbles + title }

    var isMeasured: Bool { page > 0 && header > 0 && width > 0 }

    /// Points per millisecond from which letting go counts as a flick.
    static let flick: CGFloat = 0.25

    /// Where the page comes to rest after a drag. `start` is where it began, `released` where the finger let go,
    /// `target` where the page would glide to, and `velocity` is positive while the sheet goes up.
    static func settle(
        start: CGFloat, released: CGFloat, target: CGFloat, velocity: CGFloat, full: CGFloat
    ) -> CGFloat {
        // The finger was in the photos: they glide as usual, but not past their top. So a flick back from further down
        // stops there, and only a drag that begins at the top brings the bubbles back.
        if start > full + 1 || released >= full - 1 { return max(target, full) }
        // The finger let go of the sheet, which rests half way up or at full height, never in between or beyond.
        if velocity > flick { return full }
        if velocity < -flick { return 0 }
        return released > full / 2 ? full : 0
    }
}

/// Both the two rows around the first photo and the grid below use these same squares.
nonisolated struct SearchPhotoGrid: Equatable, Sendable {
    static let spacing: CGFloat = 6
    private static let minimum: CGFloat = 150
    let width: CGFloat
    let columns: Int

    init(width: CGFloat, regular: Bool) {
        self.width = width
        columns = regular ? max(3, Int((width + Self.spacing) / (Self.minimum + Self.spacing))) : 3
    }

    var side: CGFloat { max(0, floor((width + Self.spacing) / CGFloat(columns)) - Self.spacing) }
    var beside: Int { 2 * (columns - 2) }
    var topCount: Int { 1 + beside }
}

/// One thing the search asks for, as the chips and the titles name it.
nonisolated struct SearchSelection: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case person(id: String)
        case place
        case time
        case type
        case look
        /// Words that are none of the above.
        case text
    }

    let kind: Kind
    /// "Maya", "Lisbon", "Summer", "Beach", or the words as they are.
    let name: String
    /// The words of the search that stand for it.
    let phrase: String

    var id: String { "\(kind)-\(phrase.lowercased())" }

    /// What `text` asks for, in the order it says it. `chips` and `remainder` are what `QueryParser` made of it.
    /// `shows` is what the model says the photo shows: it then names the words that are left over.
    static func read(
        _ text: String, chips: [SearchChip], remainder: String, shows: String? = nil
    ) -> [SearchSelection] {
        var out = chips.map(SearchSelection.init(chip:))
        let rest = remainder.split(separator: " ").map(String.init)
        if let shows {
            out.append(SearchSelection(kind: .look, name: shows, phrase: remainder))
        } else if rest.allSatisfy({ SearchBubbles.looks.contains(QueryParser.bare($0)) }) {
            out += rest.map(QueryParser.bare).map { SearchSelection(kind: .look, name: $0.capitalized, phrase: $0) }
        } else {
            out.append(SearchSelection(kind: .text, name: rest.joined(separator: " "), phrase: remainder))
        }
        let words = text.split(separator: " ").map { QueryParser.bare(String($0)) }
        func position(_ selection: SearchSelection) -> Int {
            guard let first = selection.phrase.split(separator: " ").first else { return words.count }
            return words.firstIndex(of: QueryParser.bare(String(first))) ?? words.count
        }
        var seen = Set<String>()
        return out.enumerated().sorted { (position($0.element), $0.offset) < (position($1.element), $1.offset) }
            .map(\.element).filter { seen.insert($0.id).inserted }
    }

    /// A word of the search as it was typed, and what it was recognized as.
    struct Word: Equatable, Sendable {
        let text: String
        var kind: Kind?
    }

    /// The words of `text`, for coloring the recognized ones. `shows` is what the model says the photo shows.
    static func words(of text: String, selections: [SearchSelection], shows: String?) -> [Word] {
        var words = text.split(separator: " ").map { Word(text: String($0)) }
        let bare = words.map { QueryParser.bare($0.text) }
        // Words that are none of the things above stay plain. Of the words the model named, only those it used count.
        for selection in selections where selection.kind != .text && !(selection.kind == .look && shows != nil) {
            let phrase = selection.phrase.split(separator: " ").map { QueryParser.bare(String($0)) }
            guard !phrase.isEmpty, bare.count >= phrase.count else { continue }
            let start = (0...(bare.count - phrase.count)).first {
                Array(bare[$0..<($0 + phrase.count)]) == phrase && words[$0].kind == nil
            }
            guard let start else { continue }
            for index in start..<(start + phrase.count) { words[index].kind = selection.kind }
        }
        // The words the model took for the photo can stand apart, so they are found one by one.
        if let shows {
            let shown = Set(shows.split(separator: " ").map(String.init))
            for index in words.indices where words[index].kind == nil && shown.contains(bare[index]) {
                words[index].kind = .look
            }
        }
        return words
    }

    /// Whether the words say something in the person's own way: three or more, some recognized and some not. Tapped
    /// bubbles are all recognized, and the page's title already names them.
    static func isSentence(_ words: [Word]) -> Bool {
        words.count >= 3 && words.contains { $0.kind == nil } && words.contains { $0.kind != nil }
    }

    init(kind: Kind, name: String, phrase: String) {
        self.kind = kind
        self.name = name
        self.phrase = phrase
    }

    private init(chip: SearchChip) {
        switch chip.kind {
        case .person(let id): self.init(kind: .person(id: id), name: chip.label, phrase: chip.phrase)
        case .city, .state, .country:
            // The parser's city names come from the server, with their capitals.
            self.init(kind: .place, name: chip.label, phrase: chip.phrase)
        case .date: self.init(kind: .time, name: chip.label, phrase: chip.phrase)
        case .everyYear:
            let words = chip.phrase.split(separator: " ").filter { $0.lowercased() != "every" }
            self.init(kind: .time, name: words.joined(separator: " ").capitalized, phrase: chip.phrase)
        case .type: self.init(kind: .type, name: chip.label, phrase: chip.phrase)
        }
    }

    /// How it reads in the line under the first one: "with Sam", "in Lisbon", "summer".
    var following: String {
        switch kind {
        case .person: "with \(name)"
        case .place: "in \(name)"
        case .time:
            // Seasons are written small; months and Christmas aren't.
            ["Spring", "Summer", "Fall", "Autumn", "Winter"].contains { name.hasPrefix($0) }
                ? name.prefix(1).lowercased() + name.dropFirst() : name
        case .type, .look: name.lowercased()
        case .text: name
        }
    }

    /// The line under the title when the photos have the page.
    static func subtitle(_ selections: [SearchSelection], mode: String?, newest: Bool = false) -> String {
        let rest = selections.dropFirst().map(\.following)
        if !rest.isEmpty { return rest.joined(separator: ", ") }
        if let mode { return "Searching \(mode.lowercased())" }
        // With words left for the server it ranks them; with only people, places and dates it lists by date.
        let ranked = selections.contains { $0.kind == .text || $0.kind == .look }
        return ranked && !newest ? "Ranked by meaning" : "Newest first"
    }
}
