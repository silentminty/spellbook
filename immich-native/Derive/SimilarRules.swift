import Foundation

/// Where "More like this" looks, and what its chip says.
nonisolated enum SimilarChip: Hashable, Sendable {
    case anywhere
    case place(city: String)
    case person(id: String, name: String)

    var title: String {
        switch self {
        case .anywhere: "Anywhere"
        case .place: "Same place"
        case .person(_, let name): "With \(name)"
        }
    }

    /// Nil for anywhere: there is nothing to narrow.
    var filter: SearchFilterDTO? {
        switch self {
        case .anywhere: nil
        case .place(let city): SearchFilterDTO(city: .init(eq: city))
        case .person(let id, _): SearchFilterDTO(personIds: .init(all: [id]))
        }
    }

    /// What the page says when there is no other photo like the one in the middle.
    var nothing: String {
        switch self {
        case .anywhere: "Nothing else looks like this."
        case .place(let city): "Nothing else like this in \(city)."
        case .person(_, let name): "Nothing else like this with \(name)."
        }
    }
}

/// The rules of the "More like this" page.
nonisolated enum SimilarRules {
    /// The chips for the photo in the middle. A chip with nothing to say isn't there, and the chosen one always is.
    /// - Parameters:
    ///   - city: The middle photo's city, if it is known.
    ///   - people: The people in it, as the server lists them; empty until that is known.
    static func chips(chosen: SimilarChip, city: String?, people: [PersonDTO]) -> [SimilarChip] {
        var chips = [SimilarChip.anywhere]
        if case .place = chosen {
            chips.append(chosen)
        } else if let city, !city.isEmpty {
            chips.append(.place(city: city))
        }
        if case .person = chosen {
            chips.append(chosen)
        } else if let first = people.first(where: { !$0.name.isEmpty && $0.isHidden != true }) {
            chips.append(.person(id: first.id, name: first.name))
        }
        return chips
    }

    /// The chip that stays chosen when `photo`, one of its results, moves to the middle: a result has the chip's person
    /// already, and its city unless the server says otherwise.
    static func carried(_ chip: SimilarChip, to photo: Asset) -> SimilarChip {
        if case .place(let city) = chip, photo.city != city { return .anywhere }
        return chip
    }

    /// The server's answer without the photo itself and without deleted photos.
    static func results(_ answer: [Asset], of photoID: String, without removed: Set<String>) -> [Asset] {
        answer.filter { $0.id != photoID && !removed.contains($0.id) }
    }
}
