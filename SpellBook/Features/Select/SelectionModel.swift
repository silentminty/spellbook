import SwiftUI

@Observable final class SelectionModel {
    var isSelecting = false
    private(set) var ids: Set<String> = []
    /// Drag-select: whether the drag adds or removes.
    private var paintAdds = true
    private var painted: Set<String> = []

    var count: Int { ids.count }
    func contains(_ id: String) -> Bool { ids.contains(id) }

    func toggle(_ id: String) {
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        Haptics.tick()
    }

    func selectAll(_ list: [String]) {
        let all = Set(list)
        if all.isSubset(of: ids) { ids.subtract(all) } else { ids.formUnion(all) }
        Haptics.tap()
    }

    func beginPaint(at id: String) {
        paintAdds = !ids.contains(id)
        painted = []
        paint(id)
    }

    func paint(_ id: String) {
        guard !painted.contains(id) else { return }
        painted.insert(id)
        if paintAdds { ids.insert(id) } else { ids.remove(id) }
        Haptics.tick()
    }

    func endPaint() { painted = [] }

    func clear() { ids = [] }

    func done() {
        isSelecting = false
        ids = []
    }
}
