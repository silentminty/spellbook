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
actor CameraPhotoStore {
    typealias Search = @Sendable (MetadataSearchBody) async throws -> SearchAssetsPageDTO

    private struct Snapshot: Codable {
        var ids: Set<String>
        let full: Date
        let updated: Date
    }

    /// The pages of an unfinished refresh, so an interrupted one continues instead of asking for them again.
    private struct Progress {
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

    private let file: URL
    private let search: Search
    private let rest: Duration
    private var snapshot: Snapshot?
    private var progress: Progress?
    private var flight: Task<Snapshot, Error>?
    private var waiters: Set<UUID> = []

    init(file: URL, rest: Duration = .milliseconds(400), search: @escaping Search) {
        self.file = file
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
                let next = try await fetch(now: now)
                try Task.checkCancellation()
                progress = nil
                save(next)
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
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(next).write(to: file, options: .atomic)
        } catch {
            // The in-memory snapshot still prevents another scan this session.
        }
    }

    /// Only one flight at a time runs this, so nothing else changes `progress` between pages.
    private func fetch(now: Date) async throws -> Snapshot {
        var state: Progress
        if let progress, (0..<3600).contains(now.timeIntervalSince(progress.started)) {
            state = progress
        } else {
            let base = snapshot.flatMap { now.timeIntervalSince($0.full) >= 30 * 86_400 ? nil : $0 }
            // EXIF can arrive after the upload. Repeat the last two days, including the filename exclusions.
            state = Progress(ids: base?.ids ?? [], full: base?.full ?? now, started: now,
                             createdAfter: base?.updated.addingTimeInterval(-2 * 86_400))
        }
        var filter = SearchFilterDTO()
        filter.type = .init(eq: "IMAGE")
        filter.make = .init()
        filter.visibility = .init(in: ["timeline"])
        if let date = state.createdAfter { filter.createdAt = .init(gte: date) }
        var first = true
        while state.pattern < Self.patterns.count {
            if !first { try await Task.sleep(for: rest) }
            first = false
            try Task.checkCancellation()
            let pattern = Self.patterns[state.pattern]
            filter.originalFileName = pattern.map { .init(like: $0) }
            let page: SearchAssetsPageDTO
            do {
                page = try await search(.init(filter: filter, size: 1000, cursor: state.cursor,
                                              orderBy: .init(), withExif: false))
            } catch {
                // The server may no longer accept the cursor: start over next time.
                if case ImmichError.http(400..<500, _) = error { progress = nil }
                throw error
            }
            for item in page.items {
                if item.type != .image || item.isTrashed || CameraPhotos.isWhatsAppName(item.originalFileName) {
                    state.ids.remove(item.id)
                } else if pattern == nil {
                    state.ids.insert(item.id)
                }
            }
            if let next = page.nextCursor {
                guard state.visited.insert(next).inserted else {
                    progress = nil
                    throw CocoaError(.fileReadCorruptFile)
                }
                state.cursor = next
            } else {
                state.pattern += 1
                state.cursor = nil
                state.visited = []
            }
            progress = state
        }
        return Snapshot(ids: state.ids, full: state.full, updated: state.started)
    }
}
