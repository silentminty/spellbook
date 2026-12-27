import SwiftUI

@Observable final class ConnectModel {
    enum Check: Equatable {
        case idle
        case checking
        case ok(URL, ServerVersionDTO)
        case tls(url: URL, host: String, fingerprint: String?, subject: String?)
        case failed(String)
    }

    enum Page {
        case cover, server, key, opened
    }

    private(set) var page: Page
    var urlText: String {
        didSet {
            guard urlText != oldValue else { return }
            resetPermissions()
            scheduleCheck()
        }
    }
    var keyText = "" { didSet { if keyText != oldValue { resetPermissions() } } }
    private(set) var check: Check = .idle
    private(set) var connecting = false
    var error: String?
    var permissions: [String: KeyPermission.Status] = [:]

    private var missingRequired: Bool {
        KeyPermission.requiredOnes.contains { permissions[$0.id] == .missing }
    }

    private var missingOptional: Bool {
        KeyPermission.optionalOnes.contains { permissions[$0.id] == .missing }
    }

    var buttonTitle: String {
        switch page {
        case .cover: return "Open with my server"
        case .server: return "Turn the page"
        case .opened: return ""
        case .key: break
        }
        if connecting { return "Connecting…" }
        if missingRequired { return "Check again" }
        return missingOptional ? "Connect anyway" : "Connect"
    }

    var missingNote: String? { Self.missingNote(permissions) }

    nonisolated static func missingNote(_ statuses: [String: KeyPermission.Status]) -> String? {
        let required = KeyPermission.requiredOnes.filter { statuses[$0.id] == .missing }
        if let only = required.first, required.count == 1 {
            return "\(only.id) is required. Add it to the key in Immich, then check again."
        }
        if !required.isEmpty {
            let names = required.map(\.id).formatted(.list(type: .and))
            return "\(names) are required. Add them to the key in Immich, then check again."
        }
        let optional = KeyPermission.optionalOnes.filter { statuses[$0.id] == .missing }
        guard let first = optional.first else { return nil }
        if optional.count == 1, let effect = first.missingEffect {
            return "No \(first.id): \(effect)."
        }
        let names = optional.map(\.id).formatted(.list(type: .and))
        return "No \(names). The features that need them won't work."
    }

    // Discard in-flight results even if the user edits a field and then undoes the edit.
    private var inputRevision = 0
    private func resetPermissions() {
        inputRevision += 1
        permissions = [:]
        error = nil
    }

    private var checkTask: Task<Void, Never>?

    init(prefill: String?, message: String?) {
        urlText = prefill ?? ""
        error = message
        page = message == nil ? .cover : (prefill?.isEmpty == false ? .key : .server)
    }

    private var started = false

    func start(app: AppModel, reduceMotion: Bool) async {
        guard !started else { return }
        started = true
        #if DEBUG
            if let key = UserDefaults.standard.string(forKey: "debugConnectKey"),
                UserDefaults.standard.string(forKey: "debugURL") != nil
            {
                page = .key
                keyText = key
                scheduleCheck(immediate: true)
                let revision = inputRevision
                await checkTask?.value
                guard !Task.isCancelled, revision == inputRevision, canAdvance else { return }
                await connect(app: app, reduceMotion: reduceMotion)
                return
            }
        #endif
        if !urlText.isEmpty { scheduleCheck(immediate: true) }
    }

    var canAdvance: Bool {
        switch page {
        case .cover: true
        case .server: resolvedURL != nil
        case .key: !connecting && resolvedURL != nil && !keyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .opened: false
        }
    }

    func next() {
        guard canAdvance else { return }
        switch page {
        case .cover: page = .server
        case .server: page = .key
        case .key, .opened: break
        }
    }

    func back() {
        switch page {
        case .key: page = .server
        case .server: page = .cover
        case .cover, .opened: return
        }
        // An error belongs to the page it came up on.
        error = nil
        inputRevision += 1
    }

    func serverAnswered(_ result: Check) {
        check = result
        if page == .key, resolvedURL == nil { page = .server }
    }

    var resolvedURL: URL? {
        if case .ok(let u, _) = check { return u }
        return nil
    }

    var isInsecure: Bool { resolvedURL?.scheme?.lowercased() == "http" }

    private func scheduleCheck(immediate: Bool = false) {
        checkTask?.cancel()
        check = .idle
        let text = urlText
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        checkTask = Task {
            if !immediate { try? await Task.sleep(for: .milliseconds(450)) }
            guard !Task.isCancelled else { return }
            check = .checking
            let result = await Self.probe(text)
            guard !Task.isCancelled else { return }
            serverAnswered(result)
        }
    }

    /// Validates with `GET /server/ping`, then reads `/server/version`.
    /// Without a scheme, tries https first and falls back to http.
    nonisolated static func probe(_ text: String) async -> Check {
        let hasScheme = text.contains("://")
        let candidates =
            hasScheme
            ? [ImmichClient.normalize(text)]
            : [
                ImmichClient.normalize(text, defaultScheme: "https"),
                ImmichClient.normalize(text, defaultScheme: "http"),
            ]
        var lastError: Check = .failed(ImmichError.invalidURL.localizedDescription)
        for case let url? in candidates {
            let c = ImmichClient(server: url, apiKey: "")
            do {
                guard try await c.ping() else {
                    lastError = .failed("That server didn't answer like Immich."); continue
                }
                let v = try await c.version()
                return .ok(url, v)
            } catch ImmichError.tls(let host, let fp, let subject) {
                return .tls(url: url, host: host, fingerprint: fp, subject: subject)
            } catch {
                lastError = .failed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            }
        }
        return lastError
    }

    func trustCurrentCertificate() {
        guard case .tls(_, let host, let fp?, _) = check else { return }
        TrustStore.shared.trust(host: host, fingerprint: fp)
        scheduleCheck(immediate: true)
    }

    func connect(app: AppModel, reduceMotion: Bool) async {
        guard page == .key, !connecting else { return }
        error = nil
        guard let url = resolvedURL else { error = "Enter a reachable server first."; return }
        let revision = inputRevision
        let key = keyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { error = "Paste an API key."; return }
        connecting = true
        defer { connecting = false }
        let client = ImmichClient(server: url, apiKey: key)
        let connectAnyway = missingOptional && !missingRequired
        permissions = [:]
        do {
            // A 403 from /users/me confirms user.read is missing even if its probe fails.
            var user: UserDTO?
            do { user = try await client.me() } catch ImmichError.forbidden { user = nil }
            var results = await client.permissionStatus()
            guard revision == inputRevision, resolvedURL == url else { return }
            if user == nil { results["user.read"] = .missing }
            permissions = results
            guard let user, !missingRequired else { Haptics.warning(); return }
            if missingOptional && !connectAnyway {
                Haptics.warning()
                return
            }
            var version: ServerVersionDTO?
            if case .ok(_, let v) = check { version = v }
            if !reduceMotion {
                // Let the last permission mark appear before the key page leaves.
                try? await Task.sleep(for: .milliseconds(750))
                guard revision == inputRevision, resolvedURL == url else { return }
            }
            open {
                try app.connected(StoredSession(serverURL: url, apiKey: key), user: user, version: version)
            }
        } catch ImmichError.unauthorized {
            guard revision == inputRevision else { return }
            error = "That API key was rejected (401). Check it in Immich web › Account Settings › API Keys."
            Haptics.warning()
        } catch {
            guard revision == inputRevision else { return }
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            Haptics.warning()
        }
    }

    // The timer and a move to the background can both finish the same opening.
    private var pendingSignIn: (page: Page, save: () throws -> Void)?

    func open(_ signIn: @escaping () throws -> Void) {
        guard page == .cover || page == .key, pendingSignIn == nil else { return }
        error = nil
        pendingSignIn = (page, signIn)
        page = .opened
        Haptics.success()
    }

    func finishOpening() {
        guard let signIn = pendingSignIn else { return }
        pendingSignIn = nil
        do {
            try signIn.save()
        } catch {
            page = signIn.page
            self.error = error.localizedDescription
            Haptics.warning()
        }
    }
}
