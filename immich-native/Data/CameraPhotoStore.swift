import Foundation

nonisolated enum CameraPhotos {
    /// WhatsApp's own file names ("IMG-20240101-WA0001.jpg", "WhatsApp Image 2024-01-01 at …").
    static func isWhatsAppName(_ name: String) -> Bool {
        name.localizedCaseInsensitiveContains("whatsapp")
            || name.range(of: #"^(IMG|VID)-\d{8}-WA\d+"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
}

/// The shared, device-only list of timeline photos that retained camera details.
/// A refresh replaces the old snapshot only after all three searches finish.
///
/// Reading the whole library takes about a page per 1,000 photos. That run saves its progress, so a new launch goes on
/// where the last one stopped, and it waits while the connection is expensive or in Low Data Mode, unless a page that
/// needs the list is open. The short checks for new photos run on any connection.
actor CameraPhotoStore {
    typealias Search = @Sendable (MetadataSearchBody) async throws -> SearchAssetsPageDTO

    private struct Snapshot: Codable {
        var ids: Set<String>
        let full: Date
        let updated: Date
    }

    /// The pages of an unfinished refresh, so an interrupted one continues instead of asking for them again.
    private struct Progress: Codable {
        var ids: Set<String>
        let full: Date
        let started: Date
        let createdAfter: Date?
        var pattern = 0
        var cursor: String?
        var visited: Set<String> = []
    }

    /// Everything with camera details, then the two WhatsApp file names to leave out.
    private static let patterns: [String?] = [nil, "whatsapp", "-WA"]

    /// A whole run may take a few launches. What was uploaded meanwhile is checked at its end.
    private static let keepsProgress: TimeInterval = 7 * 86_400
    /// Pages between two saves of a whole run's progress.
    private static let pagesPerSave = 5

    private let file: URL
    private let progressFile: URL
    private let search: Search
    private let rest: Duration
    private var snapshot: Snapshot?
    /// The unfinished run through the whole library. It is on disk too.
    private var progress: Progress?
    private var hasReadProgress = false
    private var unsavedPages = 0
    /// The unfinished check for new photos.
    private var check: Progress?
    private var isMetered: Bool
    private var openPages = 0
    /// A whole run waiting for a better connection.
    private var gate: CheckedContinuation<Void, Never>?
    private var flight: Task<Snapshot, Error>?
    private var waiters: Set<UUID> = []

    init(file: URL, rest: Duration = .milliseconds(400), isMetered: Bool = false, search: @escaping Search) {
        self.file = file
        progressFile = file.appendingPathExtension("progress")
        self.isMetered = isMetered
        self.rest = rest
        self.search = search
    }

    /// Only a complete timeline can prove that a photo has left the library.
    func cachedIDs(library: Set<String>? = nil) -> Set<String>? {
        if snapshot == nil, let data = try? Data(contentsOf: file) {
            snapshot = try? JSONDecoder().decode(Snapshot.self, from: data)
        }
        if let library, var saved = snapshot, !saved.ids.isSubset(of: library) {
            saved.ids.formIntersection(library)
            save(saved)
        }
        return snapshot?.ids
    }

    func isFresh(at now: Date) -> Bool {
        guard let snapshot else { return false }
        return now.timeIntervalSince(snapshot.updated) < 86_400
    }

    func load(now: Date = Date()) async throws -> Set<String> {
        // Joining a canceled refresh would hand back its cancellation.
        while let flight, flight.isCancelled { _ = await flight.result }
        try Task.checkCancellation()
        _ = cachedIDs()
        if let snapshot, isFresh(at: now) { return snapshot.ids }
        let token = UUID()
        waiters.insert(token)
        let shared: Task<Snapshot, Error>
        if let flight {
            shared = flight
        } else {
            shared = Task {
                defer { flight = nil }
                var next = try await refresh(now: now)
                // A run that began a day or more ago doesn't have what was uploaded since.
                if !isFresh(at: now) { next = try await refresh(now: now) }
                return next
            }
            flight = shared
        }
        defer { waiters.remove(token) }
        return try await withTaskCancellationHandler {
            let result = try await shared.value
            try Task.checkCancellation()
            return result.ids
        } onCancel: {
            Task { await self.cancel(token) }
        }
    }

    private func cancel(_ token: UUID) {
        guard waiters.remove(token) != nil, waiters.isEmpty else { return }
        flight?.cancel()
    }

    func stop() { flight?.cancel() }

    private func save(_ next: Snapshot) {
        snapshot = next
        do {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(next).write(to: file, options: .atomic)
        } catch {
            // The in-memory snapshot still prevents another scan this session.
        }
    }

    // MARK: The connection

    /// The connection became expensive or went into Low Data Mode, or stopped being so.
    func setMetered(_ metered: Bool) {
        isMetered = metered
        openGate()
    }

    /// Keep this running while a page that needs the list is open: the person waits for it, so any connection will do.
    func pageIsOpen() async {
        openPages += 1
        openGate()
        defer { openPages -= 1 }
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(3600)) }
    }

    private var mustWait: Bool { isMetered && openPages == 0 }

    private func waitForConnection() async throws {
        while mustWait {
            try Task.checkCancellation()
            await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    if Task.isCancelled { continuation.resume() } else { gate = continuation }
                }
            } onCancel: {
                Task { await self.openGate() }
            }
        }
    }

    /// Lets a waiting run look at the connection again.
    private func openGate() {
        gate?.resume()
        gate = nil
    }

    // MARK: The searches

    /// Reads the whole library the first time and once a month, otherwise only what is new.
    /// Only one flight at a time runs this, so nothing else changes `progress` or `check` between pages.
    private func refresh(now: Date) async throws -> Snapshot {
        if let snapshot {
            // With a list to go on with, a whole run doesn't have to happen on this connection.
            guard now.timeIntervalSince(snapshot.full) >= 30 * 86_400, !isMetered else {
                return try await checkForNew(since: snapshot, now: now)
            }
        }
        var state = savedProgress(at: now) ?? Progress(ids: [], full: now, started: now, createdAfter: nil)
        do {
            while state.pattern < Self.patterns.count {
                if let snapshot, isMetered {
                    saveProgress()
                    return try await checkForNew(since: snapshot, now: now)
                }
                try await waitForConnection()
                state = try await nextPage(state)
                progress = state
                unsavedPages += 1
                if unsavedPages >= Self.pagesPerSave { saveProgress() }
            }
        } catch {
            if Self.isRejected(error) { dropProgress() } else { saveProgress() }
            throw error
        }
        let next = try finish(state)
        dropProgress()
        return next
    }

    private func checkForNew(since base: Snapshot, now: Date) async throws -> Snapshot {
        var state: Progress
        if let check, (0..<3600).contains(now.timeIntervalSince(check.started)) {
            state = check
        } else {
            // EXIF can arrive after the upload. Repeat the last two days, including the filename exclusions.
            state = Progress(
                ids: base.ids, full: base.full, started: now,
                createdAfter: base.updated.addingTimeInterval(-2 * 86_400))
        }
        do {
            while state.pattern < Self.patterns.count {
                state = try await nextPage(state)
                check = state
            }
        } catch {
            if Self.isRejected(error) { check = nil }
            throw error
        }
        let next = try finish(state)
        check = nil
        return next
    }

    private func finish(_ state: Progress) throws -> Snapshot {
        try Task.checkCancellation()
        let next = Snapshot(ids: state.ids, full: state.full, updated: state.started)
        save(next)
        return next
    }

    /// The server no longer accepts the cursor, or repeats itself: start over next time.
    private static func isRejected(_ error: Error) -> Bool {
        if case ImmichError.http(400..<500, _) = error { return true }
        return (error as? CocoaError)?.code == .fileReadCorruptFile
    }

    private func nextPage(_ state: Progress) async throws -> Progress {
        var state = state
        // Not before the first page of a run or check.
        if state.pattern > 0 || state.cursor != nil { try await Task.sleep(for: rest) }
        try Task.checkCancellation()
        let pattern = Self.patterns[state.pattern]
        var filter = SearchFilterDTO()
        filter.type = .init(eq: "IMAGE")
        filter.make = .init()
        filter.visibility = .init(in: ["timeline"])
        if let date = state.createdAfter { filter.createdAt = .init(gte: date) }
        filter.originalFileName = pattern.map { .init(like: $0) }
        let page = try await search(
            .init(
                filter: filter, size: 1000, cursor: state.cursor,
                orderBy: .init(), withExif: false))
        for item in page.items {
            if item.type != .image || item.isTrashed || CameraPhotos.isWhatsAppName(item.originalFileName) {
                state.ids.remove(item.id)
            } else if pattern == nil {
                state.ids.insert(item.id)
            }
        }
        if let next = page.nextCursor {
            guard state.visited.insert(next).inserted else { throw CocoaError(.fileReadCorruptFile) }
            state.cursor = next
        } else {
            state.pattern += 1
            state.cursor = nil
            state.visited = []
        }
        return state
    }

    // MARK: Progress

    private func savedProgress(at now: Date) -> Progress? {
        if !hasReadProgress {
            hasReadProgress = true
            progress = (try? Data(contentsOf: progressFile)).flatMap {
                try? JSONDecoder().decode(Progress.self, from: $0)
            }
        }
        guard let progress, (0..<Self.keepsProgress).contains(now.timeIntervalSince(progress.started)),
            progress.pattern < Self.patterns.count
        else { return nil }
        return progress
    }

    private func saveProgress() {
        guard unsavedPages > 0, let progress else { return }
        unsavedPages = 0
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(progress).write(to: progressFile, options: .atomic)
    }

    private func dropProgress() {
        progress = nil
        unsavedPages = 0
        try? FileManager.default.removeItem(at: progressFile)
    }
}
