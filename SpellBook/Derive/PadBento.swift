import CoreGraphics
import Foundation

/// The grid of Bento on iPad: one window filled with tiles, without holes and without scrolling. The spots have the
/// sizes and the tiles fill them in order, which the user changes by moving them. Everything here is pure except the
/// store at the end. Spec: `docs/spells/home-bento-ipad.md`.
nonisolated enum PadBento {
    /// Space between tiles, across and down.
    static let gap: CGFloat = 14
    /// From the grid to the window's safe sides and bottom.
    static let margin: CGFloat = 28
    /// A lower cell stays this high and the page scrolls.
    static let minimumCell: CGFloat = 110
    /// The corner radius of every tile.
    static let radius: CGFloat = 26

    /// The grid's shape.
    enum Board: CaseIterable, Sendable {
        case wide, tall

        /// Wide in a window at least as wide as it is high.
        init(window: CGSize) { self = window.width >= window.height ? .wide : .tall }

        var columns: Int { self == .wide ? 6 : 4 }
        var rows: Int { self == .wide ? 4 : 6 }
    }

    /// A place in the grid, in cells.
    struct Spot: Equatable, Sendable {
        let column, row, columns, rows: Int

        init(_ column: Int, _ row: Int, _ columns: Int, _ rows: Int) {
            self.column = column
            self.row = row
            self.columns = columns
            self.rows = rows
        }

        /// The iPhone's tile that is closest to this spot: the style its tile draws in.
        var style: SpellTileSize { columns == 1 ? .small : rows == 1 ? .wide : .large }

        /// The smallest spot that holds both.
        func joined(with other: Spot) -> Spot {
            let left = min(column, other.column), top = min(row, other.row)
            return Spot(
                left, top, max(column + columns, other.column + other.columns) - left,
                max(row + rows, other.row + other.rows) - top)
        }
    }

    // MARK: Spots

    /// The order tiles fill the spots in until the user moves them.
    static let firstOrder: [TableObject] = [
        .spell(.yearsAgoToday), .today, .spell(.passport), .spell(.peopleOverTime), .spell(.impossibleDay),
        .spell(.livePortraits), .spell(.lastTrip), .spell(.silver), .spell(.colorOfYear), .spell(.spin),
        .spell(.wideWorld),
    ]

    /// Today and the spells on Home, in the order of their spots.
    static func tiles(_ visible: [SpellID], in order: [TableObject] = firstOrder) -> [TableObject] {
        let shown = Set(visible.map(TableObject.spell))
        return order.filter { $0 == .today || shown.contains($0) }
    }

    // MARK: Order

    // An order holds Today and every spell that has a spot, hidden and unavailable ones too, so that each of those
    // keeps its place until it shows again.

    /// The order saved as `ids`. Ids without a spot are ignored, and what is missing comes in at its place in the
    /// first order.
    static func order(saved ids: [String]) -> [TableObject] {
        var order: [TableObject] = []
        for id in ids {
            if let object = object(id), !order.contains(object) { order.append(object) }
        }
        for (place, object) in firstOrder.enumerated() where !order.contains(object) {
            order.insert(object, at: min(place, order.count))
        }
        return order
    }

    /// The tile with a spot that is saved as `id`.
    fileprivate static func object(_ id: String) -> TableObject? { firstOrder.first { $0.key == id } }

    /// `order` with `a` and `b` in each other's places.
    static func trading(_ a: TableObject, with b: TableObject, in order: [TableObject]) -> [TableObject] {
        guard let i = order.firstIndex(of: a), let j = order.firstIndex(of: b) else { return order }
        var order = order
        order.swapAt(i, j)
        return order
    }

    /// `order` with `object` in the spot before or after its own, out of those `tiles` fill. Unchanged at either end.
    static func moving(_ object: TableObject, earlier: Bool, in order: [TableObject], tiles: [TableObject])
        -> [TableObject]
    {
        guard let i = tiles.firstIndex(of: object), tiles.indices.contains(earlier ? i - 1 : i + 1) else {
            return order
        }
        return trading(object, with: tiles[earlier ? i - 1 : i + 1], in: order)
    }

    /// The order while `held` is dragged, with the finger at `point`: the tile in the hand trades places with the one
    /// whose spot is there. It starts from `lifted`, the order when it was taken, so tiles passed on the way are back
    /// where they were, and a finger that rests changes nothing. Nil over a gap or outside the grid.
    static func dragging(
        _ held: TableObject, to point: CGPoint, lifted: [TableObject], visible: [SpellID], frames: [CGRect]
    ) -> [TableObject]? {
        let tiles = tiles(visible, in: lifted)
        guard tiles.contains(held), let spot = frames.firstIndex(where: { $0.contains(point) }),
            tiles.indices.contains(spot)
        else {
            return nil
        }
        return trading(held, with: tiles[spot], in: lifted)
    }

    private static let wide = [
        Spot(0, 0, 2, 2), Spot(2, 0, 2, 2), Spot(4, 0, 2, 2), Spot(0, 2, 2, 1), Spot(2, 2, 1, 2), Spot(3, 2, 1, 1),
        Spot(4, 2, 2, 1), Spot(0, 3, 1, 1), Spot(1, 3, 1, 1), Spot(3, 3, 1, 1), Spot(4, 3, 2, 1),
    ]

    private static let tall = [
        Spot(0, 0, 2, 2), Spot(2, 0, 2, 2), Spot(0, 2, 2, 2), Spot(0, 4, 2, 1), Spot(2, 2, 1, 2), Spot(3, 2, 1, 1),
        Spot(2, 4, 2, 1), Spot(0, 5, 1, 1), Spot(1, 5, 1, 1), Spot(3, 3, 1, 1), Spot(2, 5, 2, 1),
    ]

    /// The spots that become one, by their numbers from 1 to 11, for one tile fewer each time: the first pair for 10
    /// tiles, the last for 2. A joined spot keeps the lower number.
    private static func joins(on board: Board) -> [(Int, Int)] {
        [(8, 9), (6, 10), (4, 8), (7, 11), (5, 6), (1, 2)]
            + (board == .wide ? [(5, 7), (4, 5)] : [(3, 5), (4, 7)])
            + [(1, 3)]
    }

    /// The spots for `count` tiles, from 1 to as many as `firstOrder` holds, in the order tiles fill them.
    static func spots(count: Int, on board: Board) -> [Spot] {
        let all = board == .wide ? wide : tall
        let count = min(max(count, 1), all.count)
        if count == 1 { return [Spot(0, 0, board.columns, board.rows)] }
        var spots: [Spot?] = all
        for (into, from) in joins(on: board).prefix(all.count - count) {
            if let a = spots[into - 1], let b = spots[from - 1] {
                spots[into - 1] = a.joined(with: b)
                spots[from - 1] = nil
            }
        }
        return spots.compactMap(\.self)
    }

    // MARK: Frames

    struct Grid: Equatable, Sendable {
        /// Where each spot is, from the grid's top left corner.
        let frames: [CGRect]
        /// With the margin under it. More than the room there is when the page has to scroll.
        let height: CGFloat
    }

    /// Where `spots` are in `area`: the window inside its safe edges, from where the grid starts down. The cells share
    /// it evenly.
    static func grid(_ spots: [Spot], on board: Board, in area: CGSize) -> Grid {
        let columns = CGFloat(board.columns), rows = CGFloat(board.rows)
        let width = max(0, (area.width - 2 * margin - (columns - 1) * gap) / columns)
        let height = max(minimumCell, (area.height - margin - (rows - 1) * gap) / rows)
        let frames = spots.map { spot in
            CGRect(
                x: margin + CGFloat(spot.column) * (width + gap), y: CGFloat(spot.row) * (height + gap),
                width: CGFloat(spot.columns) * width + CGFloat(spot.columns - 1) * gap,
                height: CGFloat(spot.rows) * height + CGFloat(spot.rows - 1) * gap)
        }
        return Grid(frames: frames, height: rows * height + (rows - 1) * gap + margin)
    }

    // MARK: Art

    /// How much a tile's drawn art grows in a spot bigger than the iPhone's tile of that style. Never smaller.
    static func artScale(_ size: SpellTileSize, in box: CGSize) -> CGFloat {
        let usual: CGSize =
            switch size {
            case .large: CGSize(width: 280, height: 230)
            case .wide: CGSize(width: 350, height: SpellTileSize.wide.height)
            case .small: CGSize(width: 175, height: SpellTileSize.small.height)
            }
        return max(1, min(box.width / usual.width, box.height / usual.height))
    }
}

/// Where iPad's Bento keeps its order: on this iPad only, one for both orientations. `SyncPreferences` doesn't have it.
nonisolated struct PadBentoOrderStore {
    static let key = "spells.pad.order"

    private let store: SpellPreferenceStore

    init(store: SpellPreferenceStore = UserDefaults.standard) {
        self.store = store
    }

    func load() -> [TableObject] { PadBento.order(saved: saved) }

    /// Saves the order. Ids without a spot in this version (unknown or shelved) keep their places.
    func save(_ order: [TableObject]) {
        var ids = order.map(\.key)
        for (place, id) in saved.enumerated() where PadBento.object(id) == nil && !ids.contains(id) {
            ids.insert(id, at: min(place, ids.count))
        }
        store.set(ids, forKey: Self.key)
    }

    private var saved: [String] { store.stringArray(forKey: Self.key) ?? [] }
}
