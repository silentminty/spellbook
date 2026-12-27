import Foundation

/// Finds the recent photos on this phone that the server doesn't have yet and shows them in the timeline.
///
/// SpellBook never uploads. It compares files by their SHA-1, as Immich does, so it doesn't matter which app uploaded a
/// photo. Once the server has had a photo, this store remembers it: a photo deleted there later doesn't come back.
final class PhonePhotoStore {
    /// Asks the server which of these checksums it has, Trash included. The answer maps them to the IDs there.
    typealias Find = @Sendable (_ checksums: [String]) async throws -> [String: String]

    nonisolated struct Record: Codable, Equatable, Sendable {
        nonisolated enum State: String, Codable, Sendable { case unknown, missing, uploaded }
        var modified: Date?
        var checksums: [String]
        var state = State.unknown
    }

    private nonisolated struct Saved: Codable, Sendable {
        var records: [String: Record] = [:]
        /// When every photo was last looked up on the server.
        var checkedAt: Date?
    }

    static let days = 30
    private static let batch = 100

    private let library: any PhoneLibrary
    private let timeline: TimelineStore
    private let find: Find
    private let allowsDownload: () -> Bool
    private let now: () -> Date
    private var files: (folder: SavedFiles, name: String)?
    private var saved = Saved()
    private var photos: [PhoneLibraryPhoto] = []
    /// Photos on show whose copy is on the server, by the phone photo's ID.
    private var arriving: [String: String] = [:]
    /// Deleted here, by local identifier. A check that began before that may still list them.
    private var deleted: Set<String> = []
    private var scanning: Task<Void, Never>?
    private var scansAgain = false
    private var changes: ApplePhotosChanges?
    private var changeTask: Task<Void, Never>?
    private var stopped = false
    /// A check was asked for before the account was known.
    private var isWaiting = false

    init(
        library: any PhoneLibrary = ApplePhotosLibrary(), timeline: TimelineStore,
        allowsDownload: @escaping () -> Bool = { false }, now: @escaping () -> Date = { Date() }, find: @escaping Find
    ) {
        self.library = library
        self.timeline = timeline
        self.allowsDownload = allowsDownload
        self.now = now
        self.find = find
    }

    /// What is known belongs to one account on one server.
    func configure(folder: URL, name: String) {
        guard files?.name != name || files?.folder.folder != folder else { return }
        scanning?.cancel()
        files = (.at(folder), name)
        saved = SavedFiles.decode(Saved.self, from: folder.appending(path: name)) ?? Saved()
        photos = []
        arriving = [:]
        deleted = []
        publish()
        // A check that runs for the previous account stops by itself; it goes on with this one.
        if isWaiting || scanning != nil {
            isWaiting = false
            startScan()
        }
    }

    func stop() {
        stopped = true
        scanning?.cancel()
        changeTask?.cancel()
        changes?.stop()
    }

    // MARK: Checking

    /// Looks up only the photos on show. Before the timeline refreshes, so that a photo and its new copy don't both show.
    /// Returns the ones the server has now; hand them to `replaced` once the timeline has been refreshed.
    func recheck() async -> Set<String> {
        guard !stopped, files != nil else { return [] }
        if photos.isEmpty, await library.hasAccess(asks: false) {
            photos = await library.photos(since: oldest)
            publish()
        }
        let waiting = shown.filter { arriving[$0.asset.id] == nil }
        // A server that doesn't answer shouldn't hold up the timeline.
        await withTaskGroup(of: Void.self) { group in
            group.addTask { try? await self.lookUp(waiting) }
            group.addTask { try? await Task.sleep(for: .seconds(4)) }
            await group.next()
            group.cancelAll()
        }
        publish()
        return Set(arriving.keys)
    }

    /// The timeline was refreshed after the server got these photos.
    func replaced(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        for id in ids { arriving[id] = nil }
        publish()
    }

    /// Goes through the recent photos, new ones too. The first time iOS asks for access to Apple Photos.
    func scan() async {
        startScan()
        await scanning?.value
    }

    func startScan() {
        guard !stopped else { return }
        guard files != nil else {
            isWaiting = true
            return
        }
        guard scanning == nil else {
            scansAgain = true
            return
        }
        scanning = Task(priority: .utility) {
            repeat {
                scansAgain = false
                await scanOnce()
            } while scansAgain && !stopped
            scanning = nil
        }
    }

    private var oldest: Date { now().addingTimeInterval(-Double(Self.days) * 86_400) }

    private func scanOnce() async {
        let account = files?.name
        guard await library.hasAccess(asks: true), !stopped else {
            photos = []
            publish()
            return
        }
        followChanges()
        let started = now()
        let found = await library.photos(since: oldest)
        guard account == files?.name else { return }
        photos = found
        let ids = Set(found.map(\.localIdentifier))
        // Once Apple Photos no longer lists one, it can come back from Recently Deleted.
        deleted.formIntersection(ids)
        saved.records = saved.records.filter { ids.contains($0.key) }
        publish()

        let open = found.filter { saved.records[$0.localIdentifier]?.state != .uploaded }
        var isComplete = true
        for start in stride(from: 0, to: open.count, by: Self.batch) {
            let batch = Array(open[start..<min(start + Self.batch, open.count)])
            for photo in batch {
                guard !stopped, account == files?.name else { return }
                await readChecksums(photo)
            }
            guard !stopped, account == files?.name else { return }
            do { try await lookUp(batch) } catch { isComplete = false }
            guard account == files?.name else { return }
            publish()
            save()
            // The server can't be reached: the rest waits for the next check.
            if !isComplete { break }
        }
        if isComplete { saved.checkedAt = started }
        publish()
        save()

        // Uploaded while this went on: bring in the copies.
        let uploaded = Set(arriving.keys)
        if !uploaded.isEmpty, await timeline.refreshOnce(reloadNewest: true), account == files?.name {
            replaced(uploaded)
        }
    }

    private func readChecksums(_ photo: PhoneLibraryPhoto) async {
        let id = photo.localIdentifier
        if let record = saved.records[id], record.modified == photo.modified { return }
        let account = files?.name
        guard let checksums = await library.checksums(of: id, allowsDownload: allowsDownload()),
            account == files?.name
        else { return }
        // A photo on show stays there while its edit is looked up.
        let state = saved.records[id]?.state ?? .unknown
        saved.records[id] = Record(modified: photo.modified, checksums: checksums, state: state)
    }

    private func lookUp(_ batch: [PhoneLibraryPhoto]) async throws {
        let account = files?.name
        let known = batch.filter { saved.records[$0.localIdentifier]?.state != .uploaded }
        let checksums = known.flatMap { saved.records[$0.localIdentifier]?.checksums ?? [] }
        guard !checksums.isEmpty else { return }
        let onServer = try await find(checksums)
        guard account == files?.name else { return }
        let onShow = Set(shown.map(\.asset.id))
        for photo in known {
            guard var record = saved.records[photo.localIdentifier], !record.checksums.isEmpty else { continue }
            if let copy = record.checksums.lazy.compactMap({ onServer[$0] }).first {
                record.state = .uploaded
                if onShow.contains(photo.asset.id) { arriving[photo.asset.id] = copy }
            } else {
                record.state = .missing
            }
            saved.records[photo.localIdentifier] = record
        }
    }

    // MARK: Deleting

    /// The checksums of deleted photos, and the copies the server was known to have.
    nonisolated struct Deleted: Sendable {
        var checksums: [String] = []
        var copies: Set<String> = []
    }

    /// Takes photos that were deleted from Apple Photos off the screen at once.
    func remove(_ ids: Set<String>) -> Deleted? {
        guard !ids.isEmpty else { return nil }
        var out = Deleted()
        for id in ids {
            guard let local = Asset.phoneIdentifier(in: id) else { continue }
            deleted.insert(local)
            out.checksums += saved.records[local]?.checksums ?? []
            if let copy = arriving.removeValue(forKey: id) { out.copies.insert(copy) }
        }
        publish()
        return out
    }

    /// The server's copies of deleted photos. Without a connection, only those already known.
    func copies(of photos: Deleted) async -> [String] {
        var copies = photos.copies
        for start in stride(from: 0, to: photos.checksums.count, by: Self.batch) {
            let batch = Array(photos.checksums[start..<min(start + Self.batch, photos.checksums.count)])
            guard let found = try? await find(batch) else { break }
            copies.formUnion(found.values)
        }
        return Array(copies)
    }

    // MARK: Showing

    /// Missing on the server when last looked up, still to be replaced by its copy, or taken since the last full check
    /// (without a connection). Other photos nothing is known about yet don't show: they may be on the server.
    private var shown: [PhoneLibraryPhoto] {
        photos.filter { photo in
            if deleted.contains(photo.localIdentifier) { return false }
            if arriving[photo.asset.id] != nil { return true }
            switch saved.records[photo.localIdentifier]?.state ?? .unknown {
            case .missing: return true
            case .uploaded: return false
            case .unknown: return saved.checkedAt.map { photo.asset.fileCreatedAt > $0 } ?? false
            }
        }
    }

    private func publish() {
        guard !stopped else { return }
        timeline.showPhonePhotos(shown.map { PhonePhoto(asset: $0.asset, serverID: arriving[$0.asset.id]) })
    }

    private func save() { files.map { $0.folder.write(saved, to: $0.name) } }

    /// A burst of changes, such as Apple Photos catching up with iCloud, leads to one check.
    private func followChanges() {
        guard changes == nil, library is ApplePhotosLibrary else { return }
        changes = ApplePhotosChanges { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.changeTask?.cancel()
                self.changeTask = Task {
                    do { try await Task.sleep(for: .seconds(2)) } catch { return }
                    self.startScan()
                }
            }
        }
    }
}
