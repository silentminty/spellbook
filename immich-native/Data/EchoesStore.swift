import CryptoKit
import Foundation
import Observation

/// Device-only sound clips and discovery history for a single server.
@Observable @MainActor final class EchoesStore {
    enum Status: Equatable {
        case idle, noRecordings, classifierUnavailable, storageError
    }

    nonisolated struct Progress: Codable, Equatable, Sendable {
        var completed = 0
        let total: Int
        var found = 0
    }

    nonisolated private enum Verdict: String, Codable, Sendable {
        case found, wind, withoutSound, noMatch, unreadable
    }

    private struct Round: Codable {
        var remaining: [EchoesRules.Recording]
        var progress: Progress
    }

    private struct Saved: Codable {
        var clips: [EchoesRules.Clip] = []
        var listened: [String: Verdict] = [:]
        var round: Round?
    }

    private var saved: Saved
    private(set) var status: Status = .idle
    private(set) var progress: Progress?
    var isRunning: Bool { roundTask != nil }
    var listenedCount: Int { saved.listened.count }
    var windCount: Int { saved.listened.values.count { $0 == .wind } }
    var withoutSoundCount: Int { saved.listened.values.count { $0 == .withoutSound } }
    var unmatchedCount: Int { saved.listened.values.count { $0 == .noMatch || $0 == .unreadable } }
    var clips: [EchoesRules.Clip] {
        saved.clips.sorted {
            let left = $0.recording.localDate, right = $1.recording.localDate
            return left == right ? $0.id < $1.id : left > right
        }
    }
    var radioClips: [EchoesRules.Clip] { EchoesTuning.playable(saved.clips, removed: removed) }

    private let directory: URL
    private let listen: EchoesListener.Listen
    private let access: () -> EchoesRules.Access
    private var roundTask: Task<Void, Never>?
    @ObservationIgnored private var reconciliation: Task<Void, Never>?
    @ObservationIgnored private var rng: SeededGenerator
    @ObservationIgnored private var assets: [Asset] = []
    private var removed: Set<String> = []
    @ObservationIgnored private var pendingRemovals: Set<String> = []
    @ObservationIgnored private var favorites: [String: Bool] = [:]
    @ObservationIgnored private var unavailable: Set<String> = []
    @ObservationIgnored private var complete = false
    @ObservationIgnored private var closed = false

    init(
        server: URL, root: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0],
        seed: UInt64 = UInt64.random(in: .min ... .max),
        access: @escaping () -> EchoesRules.Access, listen: @escaping EchoesListener.Listen
    ) {
        let digest = SHA256.hash(data: Data(server.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        let directory = root.appending(path: "Echoes/\(digest)", directoryHint: .isDirectory)
        self.directory = directory
        self.access = access
        self.listen = listen
        rng = SeededGenerator(seed: seed)
        let data = try? Data(contentsOf: directory.appending(path: "sounds.json"))
        var saved = data.flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
        saved.clips.removeAll { !FileManager.default.fileExists(atPath: Self.clipURL($0.fileID, in: directory).path) }
        self.saved = saved
        progress = saved.round?.progress
        let kept = Set(saved.clips.map { Self.clipURL($0.fileID, in: directory).lastPathComponent })
        if let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            for file in files where file.pathExtension == "caf" && !kept.contains(file.lastPathComponent) {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    private static func clipURL(_ id: UUID, in directory: URL) -> URL {
        directory.appending(path: id.uuidString + ".caf")
    }

    func clipURL(_ clip: EchoesRules.Clip) -> URL {
        Self.clipURL(clip.fileID, in: directory)
    }

    @discardableResult
    func updateLibrary(
        _ assets: [Asset], removed: Set<String> = [], pendingRemovals: Set<String> = [],
        favorites: [String: Bool] = [:], complete: Bool = true
    ) -> Task<Void, Never>? {
        guard !closed else { return nil }
        self.assets = assets
        self.removed = removed
        self.pendingRemovals = pendingRemovals
        self.favorites = favorites
        self.complete = complete
        return reconcile()
    }

    @discardableResult private func reconcile() -> Task<Void, Never>? {
        reconciliation?.cancel()
        let recordings = saved.clips.map(\.recording) + (saved.round?.remaining ?? [])
        guard !recordings.isEmpty else {
            reconciliation = nil
            return nil
        }
        let removed = removed.subtracting(pendingRemovals)
        let complete = complete && pendingRemovals.isEmpty
        let task = Task(priority: .utility) { [weak self, assets] in
            let unavailable = await Self.findUnavailable(recordings, assets: assets, removed: removed, complete: complete)
            guard !Task.isCancelled, let self else { return }
            self.reconciliation = nil
            self.unavailable = unavailable
            let expired = self.saved.clips.filter { unavailable.contains($0.id) }
            guard !expired.isEmpty else { return }
            var next = self.saved
            next.clips.removeAll { unavailable.contains($0.id) }
            do {
                try self.save(next)
                for clip in expired { try? FileManager.default.removeItem(at: self.clipURL(clip)) }
            } catch {
                self.status = .storageError
            }
        }
        reconciliation = task
        return task
    }

    @concurrent nonisolated private static func findUnavailable(
        _ recordings: [EchoesRules.Recording], assets: [Asset], removed: Set<String>, complete: Bool
    ) async -> Set<String> {
        EchoesRules.unavailable(recordings, in: assets, removed: removed, complete: complete)
    }

    @concurrent nonisolated private static func select(
        assets: [Asset], removed: Set<String>, favorites: [String: Bool], listened: [String: Verdict],
        clips: [EchoesRules.Clip], rng: SeededGenerator
    ) async -> ([EchoesRules.Recording], SeededGenerator) {
        var rng = rng
        return (EchoesRules.select(from: assets, removed: removed, favorites: favorites, listened: Set(listened.keys),
                                   clips: clips, using: &rng), rng)
    }

    @discardableResult func start() -> Task<Void, Never>? {
        guard !closed, roundTask == nil else { return nil }
        guard access().canDownload else { return nil }
        status = .idle
        let task = Task<Void, Never>(priority: .utility) { [weak self] in
            await self?.runRound()
        }
        roundTask = task
        return task
    }

    private func runRound() async {
        defer { roundTask = nil }
        do {
            if saved.round == nil {
                let (selected, nextRNG) = await Self.select(assets: assets, removed: removed, favorites: favorites,
                                                           listened: saved.listened, clips: saved.clips, rng: rng)
                try Task.checkCancellation()
                rng = nextRNG
                guard !selected.isEmpty else {
                    status = .noRecordings
                    return
                }
                var next = saved
                next.round = Round(remaining: selected, progress: Progress(total: selected.count))
                try save(next)
                progress = next.round?.progress
                reconcile()
            }

            while let recording = saved.round?.remaining.first {
                let access = try await checkRound()
                if !isAvailable(recording) {
                    try finish(recording, outcome: nil)
                    continue
                }
                let outcome = try await listen(recording.videoID, access)
                defer {
                    if case .clip(_, let file) = outcome { try? FileManager.default.removeItem(at: file) }
                }
                _ = try await checkRound()
                try finish(recording, outcome: isAvailable(recording) ? outcome : nil)
            }
        } catch is CancellationError {
            return
        } catch EchoesListener.Failure.classifierUnavailable {
            if !Task.isCancelled { status = .classifierUnavailable }
        } catch {
            status = .storageError
        }
    }

    private func checkRound() async throws -> EchoesRules.Access {
        while let reconciliation { await reconciliation.value }
        try Task.checkCancellation()
        let access = access()
        guard access.canDownload else { throw CancellationError() }
        return access
    }

    private func isAvailable(_ recording: EchoesRules.Recording) -> Bool {
        !removed.contains(recording.assetID) && !removed.contains(recording.videoID)
            && !unavailable.contains(recording.videoID)
    }

    private func finish(_ recording: EchoesRules.Recording, outcome: EchoesListener.Outcome?) throws {
        guard var round = saved.round else { return }
        var next = saved
        var evicted: EchoesRules.Clip?
        var installed: URL?
        switch outcome {
        case .clip(let moment, let file):
            next.listened[recording.videoID] = .found
            round.progress.found += 1
            let retention = EchoesRules.retention(for: moment, in: next.clips)
            if retention != .discard {
                let clip = EchoesRules.Clip(recording: recording, moment: moment, fileID: UUID())
                try prepareDirectory()
                let url = clipURL(clip)
                try FileManager.default.moveItem(at: file, to: url)
                installed = url
                if case .replace(let index) = retention { evicted = next.clips.remove(at: index) }
                next.clips.append(clip)
            }
        case .wind: next.listened[recording.videoID] = .wind
        case .withoutSound: next.listened[recording.videoID] = .withoutSound
        case .noMatch: next.listened[recording.videoID] = .noMatch
        case .unreadable: next.listened[recording.videoID] = .unreadable
        case .downloadFailed, nil: break
        }
        round.remaining.removeFirst()
        round.progress.completed += 1
        next.round = round.remaining.isEmpty ? nil : round
        do {
            try save(next)
        } catch {
            if let installed { try? FileManager.default.removeItem(at: installed) }
            throw error
        }
        progress = round.progress
        if let evicted { try? FileManager.default.removeItem(at: clipURL(evicted)) }
    }

    func markBad(_ clip: EchoesRules.Clip) {
        guard let index = saved.clips.firstIndex(where: { $0.id == clip.id }) else { return }
        var next = saved
        next.clips[index].isBad.toggle()
        do { try save(next) }
        catch { status = .storageError }
    }

    func stop() { roundTask?.cancel() }

    func startOver() {
        stop()
        reconciliation?.cancel()
        reconciliation = nil
        do {
            if FileManager.default.fileExists(atPath: directory.path) {
                try FileManager.default.removeItem(at: directory)
            }
            saved = Saved()
            progress = nil
            status = .idle
            unavailable = []
        } catch {
            status = .storageError
        }
    }

    func signOut() {
        closed = true
        startOver()
    }

    private func prepareDirectory() throws {
        guard !FileManager.default.fileExists(atPath: directory.path) else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var directory = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        do { try directory.setResourceValues(values) }
        catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    private func save(_ next: Saved) throws {
        try prepareDirectory()
        try JSONEncoder().encode(next).write(to: directory.appending(path: "sounds.json"), options: .atomic)
        saved = next
    }
}
