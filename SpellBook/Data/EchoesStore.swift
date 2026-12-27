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

    nonisolated private struct Round: Codable, Sendable {
        var remaining: [EchoesRules.Recording]
        var progress: Progress
    }

    nonisolated private struct Saved: Codable, Sendable {
        var clips: [EchoesRules.Clip] = []
        var listened: [String: Verdict] = [:]
        var round: Round?
        var hasStartedFinding: Bool?
    }

    private var saved: Saved
    private(set) var status: Status = .idle
    private(set) var progress: Progress?
    var isRunning: Bool { roundTask != nil }
    var isManualRunning: Bool { isRunning && !automatic }
    private var automatic = false
    private(set) var isResetting = false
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
    var spellAvailability: SpellAvailability { Spells.echoesAvailability(soundCount: radioClips.count) }

    private let directory: URL
    private let tileDefaults: UserDefaults?
    private let tileKey: String
    private var tileSelection: EchoesTuning.TileSelection
    @ObservationIgnored private var lastWrite: Task<Bool, Never>?
    @ObservationIgnored private var active = false
    @ObservationIgnored private var homeSettled = false
    @ObservationIgnored private var opening = 0
    @ObservationIgnored private var automaticRemaining: Int?
    @ObservationIgnored private var automaticFinished = false
    private let listen: EchoesListener.Listen
    private let access: () -> EchoesRules.Access
    private var roundTask: Task<Void, Never>?
    @ObservationIgnored private var reconciliation: Task<Void, Never>?
    @ObservationIgnored private var libraryRevision = 0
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
        tileDefaults: UserDefaults? = nil,
        access: @escaping () -> EchoesRules.Access, listen: @escaping EchoesListener.Listen
    ) {
        let digest = SHA256.hash(data: Data(server.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        let directory = root.appending(path: "Echoes/\(digest)", directoryHint: .isDirectory)
        self.directory = directory
        let key = "echoes.tile." + digest
        self.tileDefaults = tileDefaults
        tileKey = key
        tileSelection = EchoesTuning.TileSelection(id: tileDefaults?.string(forKey: key))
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

    nonisolated private static func clipURL(_ id: UUID, in directory: URL) -> URL {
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
        let task = reconcile()
        startAutomaticIfReady()
        return task
    }

    @discardableResult private func reconcile() -> Task<Void, Never>? {
        reconciliation?.cancel()
        libraryRevision &+= 1
        let revision = libraryRevision
        let recordings = saved.clips.map(\.recording) + (saved.round?.remaining ?? [])
        guard !recordings.isEmpty else {
            reconciliation = nil
            return nil
        }
        let removed = removed.subtracting(pendingRemovals)
        let complete = complete && pendingRemovals.isEmpty
        let task = Task(priority: .utility) { [weak self, assets] in
            let unavailable = await Self.findUnavailable(
                recordings, assets: assets, removed: removed, complete: complete)
            guard !Task.isCancelled, let self else { return }
            defer { if !Task.isCancelled { self.reconciliation = nil } }
            self.unavailable = unavailable
            guard self.saved.clips.contains(where: { unavailable.contains($0.id) }) else { return }
            _ = await self.enqueueWrite {
                guard revision == self.libraryRevision else { return }
                let expired = self.saved.clips.filter { self.unavailable.contains($0.id) }
                guard !expired.isEmpty, !self.closed, !self.isResetting else { return }
                var next = self.saved
                next.clips.removeAll { self.unavailable.contains($0.id) }
                try await self.save(next, removing: expired)
            }.value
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
        clips: [EchoesRules.Clip], limit: Int, rng: SeededGenerator
    ) async -> ([EchoesRules.Recording], SeededGenerator) {
        var rng = rng
        return (
            EchoesRules.select(
                from: assets, removed: removed, favorites: favorites, listened: Set(listened.keys),
                clips: clips, limit: limit, using: &rng), rng
        )
    }

    func setActive(_ active: Bool) {
        self.active = active
        if active { startAutomaticIfReady() }
    }

    @discardableResult func homeDidSettle() -> Task<Void, Never>? {
        homeSettled = true
        return startAutomaticIfReady()
    }

    @discardableResult func accessChanged() -> Task<Void, Never>? {
        if !access().canDownload { roundTask?.cancel() }
        return startAutomaticIfReady()
    }

    func enteredBackground() {
        active = false
        homeSettled = false
        opening &+= 1
        automaticRemaining = nil
        automaticFinished = false
        tileSelection.reopen()
        roundTask?.cancel()
    }

    @discardableResult private func startAutomaticIfReady() -> Task<Void, Never>? {
        guard active, homeSettled, complete, !automaticFinished else { return nil }
        let hasStarted = saved.hasStartedFinding ?? (!saved.listened.isEmpty || saved.round != nil)
        return start(
            automatic: true,
            limit: automaticRemaining ?? (hasStarted ? EchoesRules.laterRoundLimit : EchoesRules.roundLimit))
    }

    @discardableResult func start() -> Task<Void, Never>? {
        start(automatic: false, limit: EchoesRules.roundLimit)
    }

    private func start(automatic: Bool, limit: Int) -> Task<Void, Never>? {
        guard !closed, !isResetting, roundTask == nil, access().canDownload, limit > 0 else { return nil }
        status = .idle
        self.automatic = automatic
        if automatic { automaticRemaining = limit } else { automaticFinished = true }
        let opening = self.opening
        let task = Task<Void, Never>(priority: automatic ? .background : .utility) { [weak self] in
            await self?.runRound(limit: limit, opening: opening, automatic: automatic)
        }
        roundTask = task
        return task
    }

    private func runRound(limit: Int, opening: Int, automatic: Bool) async {
        var remaining = limit
        var paused = false
        defer {
            if automatic, opening == self.opening, !paused { automaticFinished = true }
            roundTask = nil
            self.automatic = false
            startAutomaticIfReady()
        }
        do {
            if saved.round == nil {
                let (selected, nextRNG) = await Self.select(
                    assets: assets, removed: removed, favorites: favorites,
                    listened: saved.listened, clips: saved.clips, limit: limit, rng: rng)
                _ = try await checkRound()
                rng = nextRNG
                guard !selected.isEmpty else {
                    status = .noRecordings
                    return
                }
                let didSave = await enqueueWrite {
                    try self.checkCommit()
                    var next = self.saved
                    next.hasStartedFinding = true
                    next.round = Round(remaining: selected, progress: Progress(total: selected.count))
                    try await self.save(next)
                    self.progress = next.round?.progress
                    self.reconcile()
                }.value
                _ = try checkAccess()
                guard didSave else { return }
            }

            while remaining > 0, let recording = saved.round?.remaining.first {
                let access = try await checkRound()
                let outcome = isAvailable(recording) ? try await listen(recording.videoID, access) : nil
                defer {
                    if case .clip(_, let file) = outcome { try? FileManager.default.removeItem(at: file) }
                }
                _ = try await checkRound()
                let didSave = await enqueueWrite {
                    try self.checkCommit()
                    try await self.finish(recording, outcome: self.isAvailable(recording) ? outcome : nil)
                }.value
                if didSave {
                    remaining -= 1
                    if automatic, opening == self.opening { automaticRemaining = remaining }
                }
                _ = try checkAccess()
                guard didSave else { return }
            }
        } catch is CancellationError {
            paused = (Task.isCancelled || !access().canDownload) && (saved.round != nil || remaining == limit)
        } catch EchoesListener.Failure.classifierUnavailable {
            if !Task.isCancelled { status = .classifierUnavailable }
        } catch {
            status = .storageError
        }
    }

    private func checkCommit() throws {
        guard !closed, !isResetting, roundTask?.isCancelled == false, access().canDownload else {
            throw CancellationError()
        }
    }

    private func checkRound() async throws -> EchoesRules.Access {
        while let reconciliation { await reconciliation.value }
        return try checkAccess()
    }

    private func checkAccess() throws -> EchoesRules.Access {
        try Task.checkCancellation()
        let access = access()
        guard access.canDownload else { throw CancellationError() }
        return access
    }

    private func isAvailable(_ recording: EchoesRules.Recording) -> Bool {
        !removed.contains(recording.assetID) && !removed.contains(recording.videoID)
            && !unavailable.contains(recording.videoID)
    }

    private func finish(_ recording: EchoesRules.Recording, outcome: EchoesListener.Outcome?) async throws {
        guard var round = saved.round else { return }
        var next = saved
        next.hasStartedFinding = true
        var evicted: [EchoesRules.Clip] = []
        var install: (from: URL, to: URL)?
        let verdict: Verdict?
        switch outcome {
        case .clip(let moment, let file):
            verdict = .found
            round.progress.found += 1
            let retention = EchoesRules.retention(for: moment, in: next.clips)
            if retention != .discard {
                let clip = EchoesRules.Clip(recording: recording, moment: moment, fileID: UUID())
                install = (file, clipURL(clip))
                if case .replace(let index) = retention { evicted.append(next.clips.remove(at: index)) }
                next.clips.append(clip)
            }
        case .wind: verdict = .wind
        case .withoutSound: verdict = .withoutSound
        case .noMatch: verdict = .noMatch
        case .unreadable: verdict = .unreadable
        case .downloadFailed, nil: verdict = nil
        }
        round.remaining.removeFirst()
        round.progress.completed += 1
        next.round = round.remaining.isEmpty ? nil : round
        let heard = verdict.map { (id: recording.videoID, verdict: $0) }
        try await save(next, heard: heard, installing: install, removing: evicted)
        progress = round.progress
    }

    @discardableResult func markBad(_ clip: EchoesRules.Clip) -> Task<Bool, Never> {
        enqueueWrite {
            guard !self.closed, !self.isResetting,
                let index = self.saved.clips.firstIndex(where: { $0.id == clip.id })
            else { return }
            var next = self.saved
            next.clips[index].isBad.toggle()
            try await self.save(next)
        }
    }

    func stop() {
        automaticFinished = true
        roundTask?.cancel()
    }

    func stopManual() {
        if !automatic { roundTask?.cancel() }
    }

    @discardableResult func startOver() -> Task<Bool, Never> {
        stop()
        reconciliation?.cancel()
        reconciliation = nil
        isResetting = true
        return enqueueWrite {
            defer { self.isResetting = false }
            try await Self.remove(self.directory)
            self.saved = Saved()
            self.progress = nil
            self.status = .idle
            self.unavailable = []
            self.tileDefaults?.removeObject(forKey: self.tileKey)
            self.tileSelection = EchoesTuning.TileSelection(id: nil)
        }
    }

    @discardableResult func signOut() -> Task<Bool, Never> {
        closed = true
        return startOver()
    }

    func tileStation(day: Date) -> EchoesTuning.Station? {
        tileSelection.station(in: tileDial(day: day))
    }

    var tileNeedsTuning: Bool { tileSelection.openingPending }

    func tuneTile(day: Date) -> (from: EchoesTuning.Station, to: EchoesTuning.Station)? {
        let dial = tileDial(day: day)
        guard let tuning = tileSelection.tune(in: dial) else { return nil }
        tileDefaults?.set(tuning.to.id, forKey: tileKey)
        return tuning
    }

    func rememberTileSound(_ id: String?) {
        guard !closed, !isResetting, let id, radioClips.contains(where: { $0.id == id }) else { return }
        tileSelection.remember(id)
        tileDefaults?.set(id, forKey: tileKey)
    }

    private func tileDial(day: Date) -> EchoesTuning.Dial {
        EchoesTuning.Dial(clips: radioClips, day: day, keeping: tileSelection.id)
    }

    /// Read the latest committed state in each operation. A reset queues behind any
    /// write already in flight, so it cannot be followed by a stale snapshot.
    private func enqueueWrite(_ operation: @escaping @MainActor () async throws -> Void) -> Task<Bool, Never> {
        let previous = lastWrite
        let task = Task { @MainActor in
            _ = await previous?.value
            do {
                try await operation()
                return true
            } catch is CancellationError {
                return false
            } catch {
                self.status = .storageError
                return false
            }
        }
        lastWrite = task
        return task
    }

    private func save(
        _ next: Saved, heard: (id: String, verdict: Verdict)? = nil,
        installing clip: (from: URL, to: URL)? = nil, removing expired: [EchoesRules.Clip] = []
    ) async throws {
        saved = try await Self.write(next, heard: heard, installing: clip, in: directory)
        if !expired.isEmpty { await Self.removeClips(expired, in: directory) }
    }

    @concurrent nonisolated private static func write(
        _ snapshot: Saved, heard: (id: String, verdict: Verdict)?,
        installing clip: (from: URL, to: URL)?, in directory: URL
    ) async throws -> Saved {
        var next = snapshot
        if let heard { next.listened[heard.id] = heard.verdict }
        var directory = directory
        if !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            do { try directory.setResourceValues(values) } catch {
                try? FileManager.default.removeItem(at: directory)
                throw error
            }
        }
        if let clip { try FileManager.default.moveItem(at: clip.from, to: clip.to) }
        do {
            try JSONEncoder().encode(next).write(to: directory.appending(path: "sounds.json"), options: .atomic)
        } catch {
            if let clip { try? FileManager.default.removeItem(at: clip.to) }
            throw error
        }
        return next
    }

    @concurrent nonisolated private static func removeClips(_ clips: [EchoesRules.Clip], in directory: URL) async {
        for clip in clips { try? FileManager.default.removeItem(at: clipURL(clip.fileID, in: directory)) }
    }

    @concurrent nonisolated private static func remove(_ directory: URL) async throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }
}
