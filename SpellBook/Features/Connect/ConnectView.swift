import SwiftUI

@Observable final class ConnectModel {
    enum Check: Equatable {
        case idle
        case checking
        case ok(URL, ServerVersionDTO)
        case tls(url: URL, host: String, fingerprint: String?, subject: String?)
        case failed(String)
    }

    var urlText: String { didSet { if urlText != oldValue { resetPermissions() } } }
    var keyText = "" { didSet { if keyText != oldValue { resetPermissions() } } }
    var check: Check = .idle
    var connecting = false
    var error: String?
    var permissions: [String: KeyPermission.Status] = [:]

    private var missingRequired: Bool {
        KeyPermission.requiredOnes.contains { permissions[$0.id] == .missing }
    }

    private var missingOptional: Bool {
        KeyPermission.optionalOnes.contains { permissions[$0.id] == .missing }
    }

    var buttonTitle: String {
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
    }

    private var checkTask: Task<Void, Never>?

    init(prefill: String?, message: String?) {
        urlText = prefill ?? ""
        error = message
        if prefill?.isEmpty == false { scheduleCheck(immediate: true) }
    }

    var resolvedURL: URL? {
        if case .ok(let u, _) = check { return u }
        return nil
    }

    var isInsecure: Bool { resolvedURL?.scheme?.lowercased() == "http" }

    func scheduleCheck(immediate: Bool = false) {
        checkTask?.cancel()
        let text = urlText
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { check = .idle; return }
        checkTask = Task {
            if !immediate { try? await Task.sleep(for: .milliseconds(450)) }
            guard !Task.isCancelled else { return }
            check = .checking
            let result = await Self.probe(text)
            guard !Task.isCancelled else { return }
            check = result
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

    func connect(app: AppModel) async {
        guard !connecting else { return }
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
            try app.connected(StoredSession(serverURL: url, apiKey: key), user: user, version: version)
            Haptics.success()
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
}

/// 5.1 Connect — server URL + API key, restyled into Ambient glass.
struct ConnectView: View {
    @Environment(AppModel.self) private var app
    @State var model: ConnectModel
    @FocusState private var focus: Field?
    @State private var showKey = false
    enum Field { case url, key }

    var body: some View {
        ZStack {
            AmbientBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header.rise()
                    serverField.rise(delay: 0.06)
                    keyField.rise(delay: 0.12)
                    if let error = model.error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(Color(hex: 0xFFB4A8))
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .glass(cornerRadius: 18, fill: 0.08)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                            .accessibilityAddTraits(.updatesFrequently)
                    }
                    if let missing = model.missingNote {
                        Text(missing).font(.footnote).foregroundStyle(Color(hex: 0xFFB4A8))
                            .fixedSize(horizontal: false, vertical: true)
                            .transition(.opacity)
                    }
                    VStack(spacing: 12) {
                        connectButton
                        samplesButton
                    }
                    .rise(delay: 0.18)
                    help.rise(delay: 0.24)
                }
                .padding(24)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .animation(Motion.snappy, value: model.check)
        .animation(Motion.snappy, value: model.error)
        .animation(Motion.snappy, value: model.permissions)
        .onChange(of: model.missingNote) { _, note in
            if let note { AccessibilityNotification.Announcement(note).post() }
        }
        // Not on a first visit: the keyboard would cover the sample photos.
        .onAppear { if !model.urlText.isEmpty, model.keyText.isEmpty { focus = .key } }
        #if DEBUG
            .task {
                guard let k = UserDefaults.standard.string(forKey: "debugConnectKey") else { return }
                model.keyText = k
                focus = nil
                for _ in 0..<50 where model.resolvedURL == nil { try? await Task.sleep(for: .milliseconds(100)) }
                await model.connect(app: app)
            }
        #endif
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                Circle().fill(app.ambient.accent.opacity(0.25)).frame(width: 64, height: 64).blur(radius: 10)
                Image(systemName: "photo.stack.fill").font(.system(size: 30, weight: .semibold)).foregroundStyle(
                    app.ambient.accent)
            }
            .bob(amplitude: 5, period: 4)
            .accessibilityHidden(true)
            Text("Connect").titleStyle(64)
            Text("Your Immich server, your photos.").font(.title3.weight(.medium)).foregroundStyle(Tokens.textSecondary)
        }
    }

    private var serverField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Server URL").capsLabel()
            HStack(spacing: 10) {
                Image(systemName: "server.rack").foregroundStyle(Tokens.textSecondary).accessibilityHidden(true)
                TextField(
                    "", text: $model.urlText,
                    prompt: Text("https://photos.example.com").foregroundStyle(.white.opacity(0.45))
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .textContentType(.URL)
                .submitLabel(.next)
                .focused($focus, equals: .url)
                .onSubmit { focus = .key }
                .onChange(of: model.urlText) { model.scheduleCheck() }
                .foregroundStyle(.white)
                .accessibilityLabel("Server URL")
                statusBadge
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 54)
            .glass(cornerRadius: 18)

            switch model.check {
            case .tls(_, let host, let fp, let subject):
                VStack(alignment: .leading, spacing: 8) {
                    Label(
                        "\(host) uses a certificate this device doesn't trust.",
                        systemImage: "lock.trianglebadge.exclamationmark"
                    )
                    .font(.callout.weight(.medium)).foregroundStyle(.white)
                    if let subject { Text(subject).font(.caption).foregroundStyle(Tokens.textSecondary) }
                    if let fp {
                        Text("SHA-256 \(fp)").font(.caption2.monospaced()).foregroundStyle(Tokens.textSecondary)
                            .textSelection(.enabled)
                        Button("Trust this certificate") { model.trustCurrentCertificate() }
                            .font(.callout.weight(.semibold))
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .glassCapsule(fill: 0.16)
                            .foregroundStyle(.white)
                    }
                }
                .padding(14)
                .glass(cornerRadius: 18, fill: 0.08)
            case .failed(let msg):
                Text(msg).font(.footnote).foregroundStyle(Color(hex: 0xFFB4A8))
            case .ok where model.isInsecure:
                Label(
                    "This connection isn't encrypted. Use it only on a network you trust.",
                    systemImage: "lock.open.fill"
                )
                .font(.footnote).foregroundStyle(Color(hex: 0xFFD60A))
            default:
                EmptyView()
            }
        }
    }

    @ViewBuilder private var statusBadge: some View {
        switch model.check {
        case .checking:
            ProgressView().tint(.white).accessibilityLabel("Checking server")
        case .ok(_, let v):
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                Text(v.display).tabular()
            }
            .font(.footnote.weight(.bold))
            .foregroundStyle(Color(hex: 0x30D158))
            .transition(.scale.combined(with: .opacity))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Server found, version \(v.display)")
        case .failed, .tls:
            Image(systemName: "xmark.circle.fill").foregroundStyle(Color(hex: 0xFF6961)).accessibilityLabel(
                "Server not reachable")
        case .idle:
            EmptyView()
        }
    }

    private var keyField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("API key").capsLabel()
            HStack(spacing: 10) {
                Image(systemName: "key.fill").foregroundStyle(Tokens.textSecondary).accessibilityHidden(true)
                Group {
                    if showKey {
                        TextField(
                            "", text: $model.keyText,
                            prompt: Text("Paste your key").foregroundStyle(.white.opacity(0.45)))
                    } else {
                        SecureField(
                            "", text: $model.keyText,
                            prompt: Text("Paste your key").foregroundStyle(.white.opacity(0.45)))
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: .key)
                .submitLabel(.go)
                .onSubmit { Task { await model.connect(app: app) } }
                .foregroundStyle(.white)
                .accessibilityLabel("API key")
                Button {
                    showKey.toggle()
                } label: {
                    Image(systemName: showKey ? "eye.slash" : "eye").frame(width: 44, height: 44)
                }
                .foregroundStyle(Tokens.textSecondary)
                .accessibilityLabel(showKey ? "Hide key" : "Show key")
                Button {
                    if let s = UIPasteboard.general.string {
                        model.keyText = s.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                } label: {
                    Text("Paste").font(.footnote.weight(.bold)).padding(.horizontal, 12).frame(minHeight: 32)
                }
                .foregroundStyle(.white)
                .glassCapsule(fill: 0.16)
                .frame(minHeight: 44)
            }
            .padding(.leading, 16).padding(.trailing, 8)
            .frame(minHeight: 54)
            .glass(cornerRadius: 18)
        }
    }

    private var help: some View {
        VStack(alignment: .leading, spacing: 16) {
            PermissionList(statuses: model.permissions)
            Text("Make a key in Immich web › Account Settings › API Keys.")
                .font(.footnote).foregroundStyle(Tokens.textSecondary)
        }
    }

    /// A look around for anyone without a server, and for app review.
    private var samplesButton: some View {
        Button {
            focus = nil
            do {
                try app.openSamples()
                Haptics.success()
            } catch {
                model.error = error.localizedDescription
                Haptics.warning()
            }
        } label: {
            Label("Try with sample photos", systemImage: "sparkles")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 56)
                .glassCapsule(fill: 0.12)
        }
        .buttonStyle(.plain)
        .disabled(model.connecting)
        .accessibilityHint("Opens SpellBook with photos that come with the app. No server needed.")
    }

    private var connectButton: some View {
        Button {
            Task { await model.connect(app: app) }
        } label: {
            HStack {
                if model.connecting { ProgressView().tint(.black) }
                Text(model.buttonTitle).font(.headline)
            }
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Capsule().fill(app.ambient.accent))
            .sheen(cornerRadius: 28)
        }
        .buttonStyle(.plain)
        .disabled(model.connecting || model.resolvedURL == nil || model.keyText.isEmpty)
        .opacity(model.resolvedURL == nil || model.keyText.isEmpty ? 0.5 : 1)
        .accessibilityHint("Checks the key and opens your library")
    }
}
