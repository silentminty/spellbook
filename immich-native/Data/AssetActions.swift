import SwiftUI

struct Toast: Identifiable, Equatable {
    let id = UUID()
    var message: String
    var actionTitle: String?
    var isError = false
    var action: (() -> Void)?

    static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
}

/// Delete / restore / favourite with optimistic updates and rollback.
@Observable final class AssetActions {
    private let client: ImmichClient
    private let timeline: TimelineStore
    private let trash: TimelineStore
    var toast: Toast?
    /// Assets removed this session; other lists (search, people) filter on it.
    private(set) var removedIDs: Set<String> = []
    /// Favourite overrides until lists reload.
    private(set) var favoriteOverrides: [String: Bool] = [:]
    private var toastTask: Task<Void, Never>?

    init(client: ImmichClient, timeline: TimelineStore, trash: TimelineStore) {
        self.client = client
        self.timeline = timeline
        self.trash = trash
    }

    func isFavorite(_ a: Asset) -> Bool { favoriteOverrides[a.id] ?? a.isFavorite }

    func show(_ t: Toast, seconds: Double = 5) {
        toastTask?.cancel()
        withAnimation(Motion.spring) { toast = t }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.spring) { if toast?.id == t.id { toast = nil } }
        }
    }

    /// Move to Trash (default). Shows an Undo toast that restores.
    func moveToTrash(_ ids: [String]) async {
        guard !ids.isEmpty else { return }
        let set = Set(ids)
        let snap = timeline.remove(set)
        removedIDs.formUnion(set)
        do {
            try await client.delete(ids, force: false)
            Haptics.success()
            let n = ids.count
            show(Toast(message: n == 1 ? "Moved to Trash" : "Moved \(n) items to Trash", actionTitle: "Undo") { [weak self] in
                Task { await self?.undoTrash(ids, snapshot: snap) }
            })
            Task { await trash.invalidate() }
        } catch {
            timeline.rollback(snap)
            removedIDs.subtract(set)
            show(Toast(message: "Couldn't delete: \(Self.describe(error))", isError: true))
        }
    }

    private func undoTrash(_ ids: [String], snapshot: TimelineStore.RemovalSnapshot) async {
        do {
            try await client.restore(ids)
            timeline.rollback(snapshot)
            removedIDs.subtract(ids)
            show(Toast(message: "Restored"), seconds: 2)
            Task { await trash.invalidate() }
        } catch {
            show(Toast(message: "Couldn't restore: \(Self.describe(error))", isError: true))
        }
    }

    /// Delete permanently (`force: true`).
    func deletePermanently(_ ids: [String]) async {
        guard !ids.isEmpty else { return }
        let set = Set(ids)
        let snap = timeline.remove(set)
        let trashSnap = trash.remove(set)
        removedIDs.formUnion(set)
        do {
            try await client.delete(ids, force: true)
            Haptics.success()
            show(Toast(message: ids.count == 1 ? "Deleted permanently" : "Deleted \(ids.count) items permanently"), seconds: 3)
        } catch {
            timeline.rollback(snap)
            trash.rollback(trashSnap)
            removedIDs.subtract(set)
            show(Toast(message: "Couldn't delete: \(Self.describe(error))", isError: true))
        }
    }

    func restoreFromTrash(_ ids: [String]) async {
        guard !ids.isEmpty else { return }
        let snap = trash.remove(Set(ids))
        do {
            try await client.restore(ids)
            removedIDs.subtract(ids)
            Haptics.success()
            show(Toast(message: ids.count == 1 ? "Restored" : "Restored \(ids.count) items"), seconds: 3)
            Task { await timeline.invalidate() }
        } catch {
            trash.rollback(snap)
            show(Toast(message: "Couldn't restore: \(Self.describe(error))", isError: true))
        }
    }

    func restoreAll() async {
        let all = Set(trash.loadedAssets.map(\.id))
        let snap = trash.remove(all)
        do {
            let n = try await client.restoreAll()
            removedIDs = []
            show(Toast(message: "Restored \(n) items"), seconds: 3)
            await trash.invalidate()
            await timeline.invalidate()
        } catch {
            trash.rollback(snap)
            show(Toast(message: "Couldn't restore: \(Self.describe(error))", isError: true))
        }
    }

    func emptyTrash() async {
        let all = Set(trash.loadedAssets.map(\.id))
        let snap = trash.remove(all)
        do {
            let n = try await client.emptyTrash()
            show(Toast(message: "Emptied Trash (\(n) items)"), seconds: 3)
            await trash.invalidate()
        } catch {
            trash.rollback(snap)
            show(Toast(message: "Couldn't empty Trash: \(Self.describe(error))", isError: true))
        }
    }

    func toggleFavorite(_ a: Asset) async {
        let new = !isFavorite(a)
        favoriteOverrides[a.id] = new
        timeline.updateAsset(a.id) { $0.isFavorite = new }
        Haptics.tap()
        do {
            try await client.setFavorite([a.id], new)
        } catch {
            favoriteOverrides[a.id] = !new
            timeline.updateAsset(a.id) { $0.isFavorite = !new }
            show(Toast(message: "Couldn't update favourite: \(Self.describe(error))", isError: true))
        }
    }

    static func describe(_ e: Error) -> String {
        (e as? LocalizedError)?.errorDescription ?? e.localizedDescription
    }
}
