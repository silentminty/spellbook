import SwiftUI

struct Toast: Identifiable, Equatable {
    let id = UUID()
    var message: String
    var actionTitle: String?
    var isError = false
    /// The Viewer shows it too. Others wait on the page underneath.
    var showsOverViewer = false
    var action: (() -> Void)?

    static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
}

/// Delete / restore / favorite with optimistic updates and rollback.
@Observable final class AssetActions {
    private let client: ImmichClient
    private let timeline: TimelineStore
    private let trash: TimelineStore
    var toast: Toast?
    /// Assets removed this session; other lists (search, people) filter on it.
    private(set) var removedIDs: Set<String> = []
    /// Optimistic removals still awaiting the server response.
    private(set) var pendingRemovalIDs: Set<String> = []
    /// The Undo button is on screen, so the last removal may not be final.
    var canUndo: Bool { toast?.action != nil }
    /// Favorite overrides until lists reload.
    private(set) var favoriteOverrides: [String: Bool] = [:]
    /// Of `removedIDs`, those that no restoring brings back.
    @ObservationIgnored private var goneForGood: Set<String> = []
    /// Where the photos come from that are only on this phone.
    @ObservationIgnored weak var phonePhotos: PhonePhotoStore?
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

    enum LocalDeleteResult { case noLocalCopies, declined, deleted(count: Int) }

    /// Deletes the phone's Apple Photos copies of these assets, if any (asks for
    /// photo access the first time). iOS shows its own confirmation, which then
    /// stands in for ours: on `.deleted` the caller moves all `ids` to Trash; on
    /// `.declined` nothing happens; on `.noLocalCopies` the caller shows its sheet.
    /// Photos that are only on the phone are deleted with them, after the same prompt.
    func deleteLocalCopies(_ ids: [String], known: [String: AssetDTO] = [:]) async -> LocalDeleteResult {
        // The sample photos aren't in Apple Photos: don't ask for access.
        guard client.samples == nil else { return .noLocalCopies }
        guard !ids.isEmpty, await LocalPhotos.requestAccessIfNeeded() else { return .noLocalCopies }
        let onlyOnPhone = ids.compactMap(Asset.phoneIdentifier)
        let ids = ids.filter { Asset.phoneIdentifier(in: $0) == nil }
        let client = client
        var details = known
        await withTaskGroup(of: AssetDTO?.self) { g in
            for id in ids.prefix(500) where details[id]?.checksum == nil {
                g.addTask { try? await client.asset(id) }
            }
            for await d in g { if let d { details[d.id] = d } }
        }
        let targets = ids.compactMap { id -> LocalPhotos.Target? in
            guard let d = details[id], let sum = d.checksum, !sum.isEmpty else { return nil }
            return LocalPhotos.Target(
                assetID: id, checksum: sum, created: d.fileCreatedAt,
                isVideo: d.type == .video, fileName: d.originalFileName)
        }
        let local = Set(await LocalPhotos.matches(targets).values).union(onlyOnPhone)
        guard !local.isEmpty else { return .noLocalCopies }
        return await LocalPhotos.delete(localIdentifiers: Array(local)) ? .deleted(count: local.count) : .declined
    }

    /// After `.deleted`: the photos that were only on the phone leave the app, and the others move to Trash.
    func finishDeleting(_ ids: [String], onPhone: Int) async {
        let onlyOnPhone = Set(ids.filter { Asset.phoneIdentifier(in: $0) != nil })
        let uploaded = ids.filter { !onlyOnPhone.contains($0) }
        let deleted = phonePhotos?.remove(onlyOnPhone)
        if uploaded.isEmpty {
            Haptics.success()
            show(
                Toast(message: onPhone == 1 ? "Deleted from iPhone" : "Deleted \(onPhone) items from iPhone"),
                seconds: 3)
        } else {
            await moveToTrash(uploaded, onPhone: onPhone)
        }
        // One of them may have been uploaded since the last check: its copy goes to Trash too.
        guard let deleted, let copies = await phonePhotos?.copies(of: deleted), !copies.isEmpty else { return }
        do {
            try await timeline.whileEditing { try await client.delete(copies, force: false) }
            timeline.remove(Set(copies))
            removedIDs.formUnion(copies)
            await trash.invalidate()
        } catch {
            show(Toast(message: "Couldn't delete the uploaded copy: \(Self.describe(error))", isError: true))
        }
    }

    /// Move to Trash (default). Shows an Undo toast that restores.
    /// `onPhone`: how many were also deleted from Apple Photos (Undo can't bring those back).
    func moveToTrash(_ ids: [String], onPhone: Int = 0) async {
        guard !ids.isEmpty else { return }
        let set = Set(ids)
        pendingRemovalIDs.formUnion(set)
        defer { pendingRemovalIDs.subtract(set) }
        let snap = timeline.remove(set)
        removedIDs.formUnion(set)
        do {
            try await timeline.whileEditing { try await client.delete(ids, force: false) }
            Haptics.success()
            let n = ids.count
            let base = n == 1 ? "Moved to Trash" : "Moved \(n) items to Trash"
            show(
                Toast(message: onPhone > 0 ? base + " and deleted from iPhone" : base, actionTitle: "Undo") {
                    [weak self] in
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
        pendingRemovalIDs.formUnion(ids)
        defer { pendingRemovalIDs.subtract(ids) }
        do {
            try await timeline.whileEditing { try await client.restore(ids) }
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
        pendingRemovalIDs.formUnion(set)
        defer { pendingRemovalIDs.subtract(set) }
        let snap = timeline.remove(set)
        let trashSnap = trash.remove(set)
        removedIDs.formUnion(set)
        do {
            try await timeline.whileEditing { try await client.delete(ids, force: true) }
            goneForGood.formUnion(set)
            Haptics.success()
            show(
                Toast(message: ids.count == 1 ? "Deleted permanently" : "Deleted \(ids.count) items permanently"),
                seconds: 3)
        } catch {
            timeline.rollback(snap)
            trash.rollback(trashSnap)
            removedIDs.subtract(set)
            show(Toast(message: "Couldn't delete: \(Self.describe(error))", isError: true))
        }
    }

    func restoreFromTrash(_ ids: [String]) async {
        guard !ids.isEmpty else { return }
        let months = trash.months(of: Set(ids))
        let snap = trash.remove(Set(ids))
        do {
            try await timeline.whileEditing { try await client.restore(ids) }
            removedIDs.subtract(ids)
            Haptics.success()
            show(Toast(message: ids.count == 1 ? "Restored" : "Restored \(ids.count) items"), seconds: 3)
            Task { await timeline.reload(months) }
        } catch {
            trash.rollback(snap)
            show(Toast(message: "Couldn't restore: \(Self.describe(error))", isError: true))
        }
    }

    func restoreAll() async {
        let all = Set(trash.loadedAssets.map(\.id))
        let months = trash.listedMonths
        let snap = trash.remove(all)
        do {
            let n = try await timeline.whileEditing { try await client.restoreAll() }
            // The library index may still hold a photo that is gone for good, so that one stays hidden.
            removedIDs = goneForGood
            show(Toast(message: "Restored \(n) items"), seconds: 3)
            await trash.invalidate()
            await timeline.reload(months)
        } catch {
            trash.rollback(snap)
            show(Toast(message: "Couldn't restore: \(Self.describe(error))", isError: true))
        }
    }

    func emptyTrash() async {
        let all = Set(trash.loadedAssets.map(\.id))
        let snap = trash.remove(all)
        let removed = removedIDs
        do {
            let n = try await client.emptyTrash()
            goneForGood.formUnion(removed)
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
            try await timeline.whileEditing { try await client.setFavorite([a.id], new) }
        } catch {
            favoriteOverrides[a.id] = !new
            timeline.updateAsset(a.id) { $0.isFavorite = !new }
            show(Toast(message: "Couldn't update favorite: \(Self.describe(error))", isError: true))
        }
    }

    static func describe(_ e: Error) -> String {
        (e as? LocalizedError)?.errorDescription ?? e.localizedDescription
    }
}
