import SwiftUI
import Network

/// App-level state: are we connected, and to which server.
@Observable final class AppModel {
    enum Phase {
        case launching
        case connect(prefill: String?, message: String?)
        case ready(Session)
    }

    var phase: Phase = .launching
    let ambient = Ambient()
    let network = NetworkMonitor()
    let sync = SyncStore(
        cloud: UbiquitousSyncCloud(), firstPassStamp: UIDevice.current.userInterfaceIdiom == .pad ? 0 : 1)
    let syncPreferences = SyncPreferences()

    /// Signing out from Settings, which stays on screen while the book goes back to sign-in's cover. True until the next
    /// session opens: Settings is still there under the fading-in sign-in, and must not bring its page back.
    private(set) var isSigningOut = false

    var session: Session? {
        if case .ready(let s) = phase { return s }
        return nil
    }

    let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    private static let seenKey = "whatsNew.seen"
    private(set) var pendingUpdate: WhatsNew.History?

    private func prepareWhatsNew(signedIn: Bool) {
        // Making a session creates this folder. Check first, since the Keychain survives a reinstall.
        let timeline = URL.cachesDirectory.appending(path: "timeline", directoryHint: .isDirectory)
        let defaults = UserDefaults.standard
        switch WhatsNew.launch(
            version: appVersion, seen: defaults.string(forKey: Self.seenKey), signedIn: signedIn,
            hasTimeline: FileManager.default.fileExists(atPath: timeline.path))
        {
        case .markCurrentSeen: defaults.set(appVersion, forKey: Self.seenKey)
        case .pending(let history): pendingUpdate = history
        case .none: break
        }
    }

    /// All windows share the same pending update. Opening it from Settings counts too.
    func takeUpdate() -> WhatsNew.History? {
        guard let history = pendingUpdate else { return nil }
        pendingUpdate = nil
        UserDefaults.standard.set(history.latest.version, forKey: Self.seenKey)
        return history
    }

    func start() {
        EchoesListener.removeLeftovers()
        Task.detached(priority: .background) {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            try? FileManager.default.removeItem(at: caches.appending(path: "clips", directoryHint: .isDirectory))
        }
        #if DEBUG
            // Simulator testing of Connect itself: -debugURL <url> -debugConnectKey <key>
            // opens Connect prefilled and taps Connect once (see ConnectView).
            if let u = UserDefaults.standard.string(forKey: "debugURL"),
                UserDefaults.standard.string(forKey: "debugConnectKey") != nil
            {
                Keychain.clear()
                prepareWhatsNew(signedIn: false)
                phase = .connect(prefill: u, message: nil)
                return
            }
            // Simulator testing: -debugURL http://127.0.0.1:2283 -debugKey <key>
            if let u = UserDefaults.standard.string(forKey: "debugURL"), let url = URL(string: u),
                let k = UserDefaults.standard.string(forKey: "debugKey")
            {
                try? Keychain.save(StoredSession(serverURL: url, apiKey: k))
            }
        #endif
        let stored = Keychain.load()
        prepareWhatsNew(signedIn: stored != nil)
        if let stored {
            // Relaunch straight to Home; verify the key in the background.
            let s = makeSession(stored)
            activate(s)
            Task { await s.refreshServerInfo() }
        } else {
            phase = .connect(prefill: Keychain.lastServer(), message: nil)
        }
    }

    func connected(_ stored: StoredSession, user: UserDTO, version: ServerVersionDTO?) throws {
        try Keychain.save(stored)
        let s = makeSession(stored)
        s.user = user
        s.version = version
        activate(s)
        Task { await s.refreshServerInfo() }
    }

    /// "Try with sample photos": the photos in the app, without a server.
    func openSamples() throws {
        try connected(SampleLibrary.session, user: SampleLibrary.user, version: nil)
    }

    /// The sample photos' dates go by today, so a new day needs them again.
    func renewSamples() {
        guard !isSigningOut, let samples = session?.client.samples, samples.day != LocalClock.today() else { return }
        try? openSamples()
    }

    /// The page that asked stays for `pause`, then sign-in's cover takes its place.
    func signOut(after pause: Duration) {
        disconnect(after: pause)
    }

    /// A 401 anywhere: back to Connect with the stored URL filled in.
    func unauthorized() {
        disconnect(message: "Your API key was rejected. Paste a new one to reconnect.")
    }

    /// Sign-in comes only after the cleanup, so that no other account can open before it has finished.
    private func disconnect(message: String? = nil, after pause: Duration? = nil) {
        guard let session, !isSigningOut else { return }
        sync.stop()
        let cleanup = session.echoes.signOut()
        session.tearDown()
        Keychain.clear()
        ambient.reset()
        let next = Phase.connect(prefill: Keychain.lastServer(), message: message)
        if pause == nil { phase = .launching } else { isSigningOut = true }
        Task {
            if let pause { try? await Task.sleep(for: pause) }
            _ = await cleanup.value
            phase = next
        }
    }

    private func makeSession(_ stored: StoredSession) -> Session {
        if stored.serverURL == SampleLibrary.server {
            // Every launch starts fresh, so what was saved about the last one is wrong.
            let months = BucketDiskCache(server: stored.serverURL, name: "main").dir.deletingLastPathComponent()
            try? FileManager.default.removeItem(at: months)
        }
        let s = Session(
            stored: stored, ambient: ambient, echoesAccess: { [network] in network.echoesAccess },
            isMetered: { [network] in network.isMetered })
        Task {
            await s.client.setUnauthorizedHandler { [weak self, weak s] in
                Task { @MainActor in
                    guard let self, let s, self.session === s else { return }
                    self.unauthorized()
                }
            }
        }
        return s
    }

    private func activate(_ session: Session) {
        self.session?.tearDown()
        sync.stop()
        session.sync = sync
        session.trips.onChange = { [weak session] in session?.sync?.changed() }
        session.library.onHomeChange = { [weak session] in session?.sync?.changed() }
        session.onTripAccountChange = { [weak self, weak session] in
            guard let self, let session, self.session === session else { return }
            self.startSync(for: session)
        }
        isSigningOut = false
        phase = .ready(session)
        startSync(for: session)
    }

    private func startSync(for session: Session) {
        let trips = session.trips
        let library = session.library
        // Trips made of sample photos stay out of iCloud.
        guard !session.isSample, let userID = trips.userID else { return }
        sync.start(
            server: session.serverURL, userID: userID, loadedExistingTrips: trips.loadedExistingFile,
            stores: .init(
                readAccount: {
                    AccountSyncValues(
                        trips: trips.trips, days: trips.days, hiddenSuggestions: trips.hiddenSuggestions,
                        home: library.homeOverride)
                },
                applyAccount: { values in
                    try trips.replace(
                        trips: values.trips, hiddenSuggestions: values.hiddenSuggestions, days: values.days)
                    if library.homeOverride != values.home { library.homeOverride = values.home }
                },
                readShared: syncPreferences.read,
                applyShared: syncPreferences.apply))
    }
}

/// Offline banner source.
@Observable final class NetworkMonitor {
    private(set) var isOnline = true
    var allowEchoesCellular = UserDefaults.standard.bool(forKey: "echoes.allowCellular") {
        didSet { UserDefaults.standard.set(allowEchoesCellular, forKey: "echoes.allowCellular") }
    }
    var echoesAccess: EchoesRules.Access {
        guard let path else { return .waitingForWiFi }
        return .resolve(
            online: path.status == .satisfied, expensive: path.isExpensive,
            constrained: path.isConstrained, allowCellular: allowEchoesCellular)
    }
    /// Expensive (cellular, a hotspot) or in Low Data Mode; also until the connection is known.
    var isMetered: Bool { path.map { $0.isExpensive || $0.isConstrained } ?? true }
    /// Counts network changes that leave the device online.
    private(set) var changes = 0
    private let monitor = NWPathMonitor()
    private var path: NWPath?

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in
                self?.isOnline = online
                self?.path = path
                if online { self?.changes += 1 }
            }
        }
        monitor.start(queue: DispatchQueue(label: "network.monitor"))
    }
}
