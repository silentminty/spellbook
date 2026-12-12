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

    static let lastURLKey = "connect.lastURL"

    var session: Session? {
        if case .ready(let s) = phase { return s }
        return nil
    }

    func start() {
        #if DEBUG
        // Simulator testing of Connect itself: -debugURL <url> -debugConnectKey <key>
        // opens Connect prefilled and taps Connect once (see ConnectView).
        if let u = UserDefaults.standard.string(forKey: "debugURL"), UserDefaults.standard.string(forKey: "debugConnectKey") != nil {
            Keychain.clear()
            phase = .connect(prefill: u, message: nil)
            return
        }
        // Simulator testing: -debugURL http://127.0.0.1:2283 -debugKey <key>
        if let u = UserDefaults.standard.string(forKey: "debugURL"), let url = URL(string: u),
           let k = UserDefaults.standard.string(forKey: "debugKey") {
            try? Keychain.save(StoredSession(serverURL: url, apiKey: k))
        }
        #endif
        if let stored = Keychain.load() {
            // Relaunch straight to Home; verify the key in the background.
            let s = makeSession(stored)
            phase = .ready(s)
            Task { await s.refreshServerInfo() }
        } else {
            phase = .connect(prefill: UserDefaults.standard.string(forKey: Self.lastURLKey), message: nil)
        }
    }

    func connected(_ stored: StoredSession, user: UserDTO, version: ServerVersionDTO?) throws {
        try Keychain.save(stored)
        UserDefaults.standard.set(stored.serverURL.absoluteString, forKey: Self.lastURLKey)
        let s = makeSession(stored)
        s.user = user
        s.version = version
        phase = .ready(s)
        Task { await s.refreshServerInfo() }
    }

    func signOut() {
        session?.tearDown()
        Keychain.clear()
        ambient.reset()
        phase = .connect(prefill: UserDefaults.standard.string(forKey: Self.lastURLKey), message: nil)
    }

    /// A 401 anywhere: back to Connect with the stored URL filled in.
    func unauthorized() {
        guard session != nil else { return }
        session?.tearDown()
        Keychain.clear()
        phase = .connect(prefill: UserDefaults.standard.string(forKey: Self.lastURLKey),
                         message: "Your API key was rejected. Paste a new one to reconnect.")
    }

    private func makeSession(_ stored: StoredSession) -> Session {
        let s = Session(stored: stored, ambient: ambient)
        Task {
            await s.client.setUnauthorizedHandler { [weak self] in
                Task { @MainActor in self?.unauthorized() }
            }
        }
        return s
    }
}

/// Offline banner source.
@Observable final class NetworkMonitor {
    private(set) var isOnline = true
    private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.isOnline = online }
        }
        monitor.start(queue: DispatchQueue(label: "network.monitor"))
    }
}
