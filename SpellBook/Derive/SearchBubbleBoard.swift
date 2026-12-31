import CoreGraphics

/// The bubbles above the sheet, in fixed spots. When what they offer changes, those that stay don't move and new ones
/// take the spots that others left.
nonisolated struct SearchBubbleBoard: Equatable, Sendable {
    struct Slot: Equatable, Sendable {
        let spot: SearchBubbleLayout.Spot
        var bubble: SearchBubble?
    }

    /// The space the spots were made for.
    struct Space: Equatable, Sendable {
        let width: CGFloat
        let height: CGFloat
        let textScale: CGFloat
        var amount: SearchBubbles.Amount = .phone
        var grow = false
    }

    /// The likeliest spot first.
    private(set) var slots: [Slot]
    let space: Space
    /// For a spot that no first bubble has, in a library with only a few of them.
    private static let spareSize: CGFloat = 96

    /// The first bubbles that fit, the selected ones among them.
    init(_ first: [SearchBubble], space: Space, isSelected: (SearchBubble) -> Bool) {
        self.space = space
        let spare = max(0, space.amount.limit - first.count)
        let sizes = first.map(\.size) + Array(repeating: Self.spareSize, count: spare)
        let spots = SearchBubbleLayout.place(
            sizes, keeping: Set(first.indices.filter { isSelected(first[$0]) }), width: space.width,
            height: space.height, textScale: space.textScale, grow: space.grow)
        slots = spots.sorted { $0.key < $1.key }
            .map { Slot(spot: $0.value, bubble: first.indices.contains($0.key) ? first[$0.key] : nil) }
    }

    /// Offers `wanted`, the likeliest first. A selected bubble stays where it is, also when it isn't among them, and
    /// so does one that is. A bubble whose photo is in `removed` gets the new one.
    mutating func show(_ wanted: [SearchBubble], removed: Set<String> = [], isSelected: (SearchBubble) -> Bool) {
        let byID = Dictionary(wanted.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var here = Set<String>()
        for index in slots.indices {
            guard let old = slots[index].bubble else { continue }
            let new = byID[old.id]
            guard new != nil || isSelected(old) else {
                slots[index].bubble = nil
                continue
            }
            here.insert(old.id)
            if let new, old.photo.map({ removed.contains($0.id) }) == true { slots[index].bubble = new }
        }
        let newcomers = wanted.filter { !here.contains($0.id) }
        for bubble in newcomers.filter(isSelected) + newcomers.filter({ !isSelected($0) }) {
            if let free = slots.firstIndex(where: { $0.bubble == nil }) {
                slots[free].bubble = bubble
            } else if isSelected(bubble),
                let least = slots.lastIndex(where: { $0.bubble.map { !isSelected($0) } ?? false })
            {
                slots[least].bubble = bubble
            }
        }
    }
}
