import Foundation
import CoreGraphics

// Rules for moving things on Home's Table: what is saved, what stacks on what, what a touch takes hold of
// and how the table scrolls along. Everything here is pure except the store at the end.
// Spec: `docs/spells/home-table.md`.

nonisolated extension TableObject {
    /// What the object is saved under.
    var key: String {
        switch self {
        case .today: "today"
        case .allPhotos: "all-photos"
        case .spell(let spell): spell.rawValue
        }
    }
}

/// Where the user has put things on the table: each one's distance from its own spot, in the mockup's
/// 390 pt units, listed from the bottom of the stack to the top. Entries this version doesn't know are
/// ignored and kept.
nonisolated struct TableMoves: Equatable, Sendable {
    struct Move: Equatable, Sendable, Codable {
        let id: String
        let x, y: Double
    }

    private(set) var moves: [Move] = []

    init(_ moves: [Move] = []) { self.moves = moves }

    /// Nil for an object that lies in its own spot.
    func offset(of object: TableObject) -> CGSize? {
        moves.last { $0.id == object.key }.map { CGSize(width: $0.x, height: $0.y) }
    }

    /// Where a moved object is in the stack: the higher, the further up. Nil for one that wasn't moved.
    func rank(of object: TableObject) -> Int? { moves.lastIndex { $0.id == object.key } }

    /// With `object` put down `offset` from its spot, on top of everything else.
    func putting(_ object: TableObject, at offset: CGSize) -> TableMoves {
        var moves = moves.filter { $0.id != object.key }
        moves.append(Move(id: object.key, x: offset.width, y: offset.height))
        return TableMoves(moves)
    }

    /// Everything back in its own spot. Only what this version knows is forgotten.
    func tidied() -> TableMoves {
        let known = Set([TableObject.today.key, TableObject.allPhotos.key] + SpellID.allCases.map(\.rawValue))
        return TableMoves(moves.filter { !known.contains($0.id) })
    }
}

/// What a touch on the table takes hold of.
nonisolated enum TableTouch: Equatable, Sendable {
    case object(TableObject)
    case bare
}

nonisolated extension SpellTable {
    /// The smallest area that can be touched.
    static let touchTarget: CGFloat = 44

    /// How high an object lies: what was moved, in the order it was put down, above the object that has the
    /// light, and that one above the rest.
    static func stackHeight(_ place: Place, lit: TableObject) -> Int {
        place.rank.map { 2 + $0 } ?? (place.object == lit ? 1 : 0)
    }

    /// The topmost object under `point`, or the bare table.
    static func touch(at point: CGPoint, places: [Place], lit: TableObject) -> TableTouch {
        // Of two at the same height the later one is drawn above.
        let top = places.enumerated().filter { contains($0.element, point) }
            .max { (stackHeight($0.element, lit: lit), $0.offset) < (stackHeight($1.element, lit: lit), $1.offset) }
        return top.map { .object($0.element.object) } ?? .bare
    }

    private static func contains(_ place: Place, _ point: CGPoint) -> Bool {
        let angle = place.tilt * .pi / 180
        let dx = point.x - place.center.x, dy = point.y - place.center.y
        // Turned back by the object's tilt.
        let x = dx * cos(angle) + dy * sin(angle), y = dy * cos(angle) - dx * sin(angle)
        return abs(x) <= max(place.size.width, touchTarget) / 2 && abs(y) <= max(place.size.height, touchTarget) / 2
    }

    /// Where the minus of an object goes: its top leading corner, kept wholly on the table.
    static func minusCenter(_ place: Place, in bounds: CGRect) -> CGPoint {
        let angle = place.tilt * .pi / 180
        let x = -place.size.width / 2, y = -place.size.height / 2
        let corner = CGPoint(
            x: place.center.x + x * cos(angle) - y * sin(angle),
            y: place.center.y + x * sin(angle) + y * cos(angle))
        return clamp(corner, size: CGSize(width: touchTarget, height: touchTarget), in: bounds)
    }

    /// The center closest to `center` that keeps something of `size` inside `bounds`.
    static func clamp(_ center: CGPoint, size: CGSize, in bounds: CGRect) -> CGPoint {
        func clamp(_ value: CGFloat, _ half: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            low + half > high - half ? (low + high) / 2 : min(high - half, max(low + half, value))
        }
        return CGPoint(
            x: clamp(center.x, size.width / 2, bounds.minX, bounds.maxX),
            y: clamp(center.y, size.height / 2, bounds.minY, bounds.maxY))
    }

    /// How close to an edge a dragged object makes the table scroll.
    static let edgeZone: CGFloat = 90
    /// The fastest the table scrolls along, in points a second.
    static let edgeSpeed: CGFloat = 620

    /// How fast the table scrolls with the finger at `y`, in a window that shows it between `top` and
    /// `bottom`. Negative is up. It gets faster the nearer the edge.
    static func scrollSpeed(finger y: CGFloat, top: CGFloat, bottom: CGFloat) -> CGFloat {
        if y < top + edgeZone { return -edgeSpeed * min(1, (top + edgeZone - y) / edgeZone) }
        if y > bottom - edgeZone { return edgeSpeed * min(1, (y - bottom + edgeZone) / edgeZone) }
        return 0
    }
}

/// Only the phone key belongs to SyncPreferences. The scrolling iPad layout has its own coordinates too.
nonisolated struct TableMovesStore {
    static let key = "table.places"

    enum Board: String, Sendable {
        case phone, narrow, wide, tall
    }

    private let board: Board
    private let store: SpellPreferenceStore
    private var storageKey: String { board == .phone ? Self.key : "table.pad.\(board.rawValue)" }

    init(board: Board = .phone, store: SpellPreferenceStore = UserDefaults.standard) {
        self.board = board
        self.store = store
    }

    func load() -> TableMoves {
        store.string(forKey: storageKey).flatMap(Self.places) ?? TableMoves()
    }

    /// The places in a saved string. Nil if it can't be read.
    static func places(in text: String) -> TableMoves? {
        (try? JSONDecoder().decode([TableMoves.Move].self, from: Data(text.utf8))).map(TableMoves.init)
    }

    func save(_ moves: TableMoves) {
        guard let data = try? JSONEncoder().encode(moves.moves), let text = String(data: data, encoding: .utf8) else {
            return
        }
        store.set(text, forKey: storageKey)
    }
}
