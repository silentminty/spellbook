import Foundation
import Observation

nonisolated enum SyncCloudChange: Sendable { case external, quotaViolation }

@MainActor protocol SyncCloud {
    func data(forKey key: String) -> Data?
    func set(_ data: Data, forKey key: String)
    func synchronize()
    func observe(_ receive: @escaping @MainActor (SyncCloudChange) -> Void) -> @MainActor () -> Void
}

@MainActor struct UbiquitousSyncCloud: SyncCloud {
    private let store: NSUbiquitousKeyValueStore

    init(store: NSUbiquitousKeyValueStore = .default) { self.store = store }

    func data(forKey key: String) -> Data? {
        guard let value = store.object(forKey: key) else { return nil }
        return value as? Data ?? Data()
    }

    func set(_ data: Data, forKey key: String) { store.set(data, forKey: key) }

    func synchronize() { store.synchronize() }

    func observe(_ receive: @escaping @MainActor (SyncCloudChange) -> Void) -> @MainActor () -> Void {
        let center = NotificationCenter.default
        let token = center.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: store, queue: nil
        ) { notification in
            let reason = notification.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
            let change: SyncCloudChange =
                reason == NSUbiquitousKeyValueStoreQuotaViolationChange ? .quotaViolation : .external
            Task { @MainActor in receive(change) }
        }
        return { center.removeObserver(token) }
    }
}

@MainActor @Observable final class SyncStore {
    enum Problem: Equatable { case full, newerVersion }

    struct LocalStores {
        let readAccount: () -> AccountSyncValues
        /// A throwing apply leaves the account values as they were before the call.
        let applyAccount: (AccountSyncValues) throws -> Void
        let readShared: () -> SharedSyncValues
        /// A throwing apply leaves the shared values as they were before the call.
        let applyShared: (SharedSyncValues) throws -> Void
    }

    private struct Session {
        let key: String
        let ledger: SyncLedger
        let stores: LocalStores
    }

    private static let enabledKey = "sync.enabled"
    private static let sharedKey = "sync.shared"
    private static let cloudByteLimit = 1_048_576

    private let cloud: any SyncCloud
    private let directory: URL
    private let defaults: UserDefaults
    private let firstPassStamp: Int64
    private let now: () -> Int64

    @ObservationIgnored private var session: Session?
    @ObservationIgnored private var discardAccountLedger = false
    @ObservationIgnored private var observationID: UUID?
    @ObservationIgnored private var stopObservation: (@MainActor () -> Void)?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var passing = false
    @ObservationIgnored private var quotaFull = false
    // Keep the stamps of an apply that succeeded before a ledger write failed.
    @ObservationIgnored private var appliedAccount: AccountDocument?
    @ObservationIgnored private var appliedShared: SharedDocument?

    var enabled: Bool {
        didSet {
            guard enabled != oldValue else { return }
            defaults.set(enabled, forKey: Self.enabledKey)
            if enabled {
                beginObserving()
            } else {
                endObserving()
            }
        }
    }

    private(set) var lastReceived: Date?
    private(set) var problem: Problem?

    init(
        cloud: any SyncCloud, directory: URL = URL.applicationSupportDirectory.appending(path: "Sync"),
        defaults: UserDefaults = .standard, firstPassStamp: Int64,
        now: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1_000) }
    ) {
        self.cloud = cloud
        self.directory = directory
        self.defaults = defaults
        self.firstPassStamp = firstPassStamp
        self.now = now
        enabled = defaults.object(forKey: Self.enabledKey) == nil || defaults.bool(forKey: Self.enabledKey)
    }

    isolated deinit { endObserving() }

    func start(server: URL, userID: String, loadedExistingTrips: Bool, stores: LocalStores) {
        stop()
        let key = "sync.account." + userID
        guard key.utf8.count <= 64 else { return }
        let file = directory.appending(path: TripStore.accountFileName(server: server.absoluteString, userID: userID))
        session = Session(key: key, ledger: SyncLedger(file: file), stores: stores)
        // Do this even with sync off: once a new trips file exists, the next launch can't tell that the old one was lost.
        discardAccountLedger = !loadedExistingTrips
        try? discardLedgerIfNeeded()
        beginObserving()
    }

    func stop() {
        endObserving()
        session = nil
        appliedAccount = nil
        appliedShared = nil
        lastReceived = nil
        problem = nil
        quotaFull = false
    }

    func changed() {
        guard let id = observationID, !passing else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            guard let self, self.observationID == id else { return }
            self.pass()
        }
    }

    func becameActive() {
        guard observationID != nil else { return }
        cloud.synchronize()
        pass()
    }

    func enteredBackground() {
        guard pending != nil else { return }
        pass()
    }

    private func discardLedgerIfNeeded() throws {
        guard discardAccountLedger, let session else { return }
        try session.ledger.remove()
        discardAccountLedger = false
    }

    private func beginObserving() {
        guard enabled, session != nil else { return }
        let id = UUID()
        observationID = id
        stopObservation = cloud.observe { [weak self] change in
            guard let self, self.observationID == id else { return }
            switch change {
            case .external: self.pass()
            case .quotaViolation:
                self.quotaFull = true
                self.problem = .full
                self.pass(allowPush: false)
            }
        }
        becameActive()
    }

    private func endObserving() {
        observationID = nil
        pending?.cancel()
        pending = nil
        stopObservation?()
        stopObservation = nil
    }

    private func pass(allowPush: Bool = true) {
        guard let id = observationID, let session, !passing else { return }
        pending?.cancel()
        pending = nil
        passing = true
        defer { passing = false }

        do {
            try discardLedgerIfNeeded()
            let stamp = now()
            let sharedLedger = SyncLedger(file: directory.appending(path: "shared.json"))
            let account = try prepare(
                key: session.key, ledger: session.ledger, applied: appliedAccount,
                local: session.stores.readAccount(), now: stamp)
            let shared = try prepare(
                key: Self.sharedKey, ledger: sharedLedger, applied: appliedShared,
                local: session.stores.readShared(), now: stamp)

            if let update = account.update, update.localDiffers {
                try session.stores.applyAccount(update.next.localValues)
                guard observationID == id else { return }
                appliedAccount = update.next
                if update.received { lastReceived = Date() }
            }
            if let update = shared.update, update.localDiffers {
                try session.stores.applyShared(update.next.localValues)
                guard observationID == id else { return }
                appliedShared = update.next
                if update.received { lastReceived = Date() }
            }
            guard observationID == id else { return }

            if let update = account.update {
                try session.ledger.save(update.next, replacing: update.previous)
                appliedAccount = nil
            }
            if let update = shared.update {
                try sharedLedger.save(update.next, replacing: update.previous)
                appliedShared = nil
            }

            if allowPush {
                // The compressed account and shared preferences draw from the same quota.
                // Keep the last cloud copy intact when an edit would exceed it.
                var blockedBySize = false
                func upload(_ bytes: Data?, key: String, other: String) {
                    guard let bytes else { return }
                    let used = cloud.data(forKey: other)?.count ?? 0
                    guard bytes.count <= Self.cloudByteLimit - used else {
                        blockedBySize = true
                        return
                    }
                    quotaFull = false
                    cloud.set(bytes, forKey: key)
                }
                upload(account.update?.upload, key: session.key, other: Self.sharedKey)
                upload(shared.update?.upload, key: Self.sharedKey, other: session.key)
                if blockedBySize { quotaFull = true }
            }
            let blocked = [account.problem, shared.problem]
            if blocked.contains(.newerVersion) {
                problem = .newerVersion
            } else {
                problem = quotaFull || blocked.contains(.full) ? .full : nil
            }
        } catch {
            // The next pass retries. Keep local edits and any stamps already applied.
        }
    }

    private struct Update<Document: SyncDocument> {
        let previous: Document?
        let next: Document
        let localDiffers: Bool
        let received: Bool
        var upload: Data?
    }

    private struct Prepared<Document: SyncDocument> {
        var update: Update<Document>?
        var problem: Problem?
    }

    private func prepare<Document: SyncDocument>(
        key: String, ledger: SyncLedger, applied: Document?,
        local: Document.Values, now: Int64
    ) throws -> Prepared<Document> {
        do {
            let remote: Document?
            if let bytes = cloud.data(forKey: key) {
                do {
                    remote = try SyncDocuments.decode(Document.self, from: bytes)
                } catch SyncDocuments.ReadError.newerVersion {
                    return Prepared(problem: .newerVersion)
                } catch SyncDocuments.ReadError.tooLarge {
                    // Preserve any document whose version cannot be read within the decoding limit.
                    return Prepared(problem: .full)
                } catch {
                    remote = nil
                }
            } else {
                remote = .empty
            }
            let previous = try ledger.read(Document.self)
            let collected = Document.collect(
                local, since: applied ?? previous, now: now, firstPassStamp: firstPassStamp)
            let next = try collected.merged(with: remote ?? .empty)
            let localDiffers = next.localValues != local
            let received = try localDiffers && next.localValues != collected.merged(with: .empty).localValues
            var update = Update(previous: previous, next: next, localDiffers: localDiffers, received: received)
            guard next != remote else { return Prepared(update: update) }
            do {
                let data = try SyncDocuments.encode(next)
                if data.count <= Self.cloudByteLimit {
                    update.upload = data
                    return Prepared(update: update)
                }
            } catch SyncDocuments.ReadError.tooLarge {
                // The ledger can still record the local changes for a later pass.
            }
            return Prepared(update: update, problem: .full)
        } catch SyncDocuments.ReadError.newerVersion {
            return Prepared(problem: .newerVersion)
        }
    }
}

private struct SyncLedger {
    let file: URL

    func read<Document: SyncDocument>(_ type: Document.Type) throws -> Document? {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
        do {
            return try SyncDocuments.decodeJSON(type, from: data)
        } catch SyncDocuments.ReadError.newerVersion {
            throw SyncDocuments.ReadError.newerVersion
        } catch {
            return nil
        }
    }

    func remove() throws {
        do {
            try FileManager.default.removeItem(at: file)
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            // There's no baseline from which to infer deletions.
        }
    }

    func save<Document: SyncDocument>(_ document: Document, replacing previous: Document?) throws {
        guard document != previous else { return }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try SyncDocuments.json(document).write(to: file, options: .atomic)
    }
}
