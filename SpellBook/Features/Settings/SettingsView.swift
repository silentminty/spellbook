import SwiftUI

/// Account, iCloud, home location override, certificate trust, caches and the
/// hidden Developer section (tap the version seven times).
struct SettingsView: View {
    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @AppStorage(TileMotion.key) private var tileMotion = true
    @AppStorage("dev.unlocked") private var devUnlocked = false
    @State private var update: WhatsNew.History?
    @State private var versionTaps = 0
    @State private var pins: [String: String] = TrustStore.shared.allPins
    @State private var homeNames: [Int: String] = [:]
    @State private var confirmSignOut = false
    @State private var cacheCleared = false
    @State private var permissions: [String: KeyPermission.Status] = [:]
    @State private var checkingPermissions = false

    var body: some View {
        @Bindable var sync = app.sync
        @Bindable var network = app.network
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Settings").titleStyle(56).padding(.top, 8)

                if session.isSample {
                    section("Sample photos") {
                        Text(
                            "You're looking at photos that come with SpellBook. Favorite and delete as you like: they are all back the next time you open the app. Leave them to connect to your own Immich server."
                        )
                        .font(.footnote).foregroundStyle(Tokens.textSecondary)
                    }
                } else {
                    section("Account") {
                        info("Server", session.serverURL.absoluteString)
                        info("Signed in as", session.user.map { "\($0.name) · \($0.email)" } ?? "—")
                        Button {
                            versionTaps += 1; if versionTaps >= 7 { devUnlocked = true; Haptics.success() }
                        } label: {
                            info("Immich", session.version?.display ?? "—")
                        }
                        .buttonStyle(.plain)
                        if session.serverURL.scheme == "http" {
                            Label("This connection isn't encrypted.", systemImage: "lock.open.fill").font(.footnote)
                                .foregroundStyle(Color(hex: 0xFFD60A))
                        }
                    }
                }

                section("Home") {
                    Toggle("Open tiles with animation", isOn: $tileMotion)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .tint(app.ambient.accent)
                        .frame(minHeight: Tokens.tapTarget)
                    Text(
                        UIDevice.current.userInterfaceIdiom == .pad
                            ? "Pages open out of their tile or charm. When off, pages open the usual way."
                            : "Photos travel between Home and the page they open. When off, pages open the usual way."
                    )
                    .font(.footnote).foregroundStyle(Tokens.textSecondary)
                }

                if !session.isSample {
                    section("iCloud") {
                        Toggle("Sync with iCloud", isOn: $sync.enabled)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .tint(app.ambient.accent)
                            .frame(minHeight: Tokens.tapTarget)
                        Text(
                            "Trips, your home location, how Home is arranged and key names. Photos are never sent to iCloud."
                        )
                        .font(.footnote).foregroundStyle(Tokens.textSecondary)
                        syncStatus
                    }

                    section("API key permissions") {
                        PermissionList(statuses: permissions)
                        permissionSummary
                        Button {
                            Task { await checkPermissions() }
                        } label: {
                            HStack(spacing: 8) {
                                if checkingPermissions { ProgressView().controlSize(.small) }
                                Text(checkingPermissions ? "Checking…" : "Check again")
                            }
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(app.ambient.accent)
                        .disabled(checkingPermissions)
                    }
                }

                section("Home location") {
                    Text("Atlas opens with your home in the center. Detected from where you take photos at night.")
                        .font(.footnote).foregroundStyle(Tokens.textSecondary)
                    choice(
                        "Automatic",
                        detail: session.library.detectedHome.map { _ in homeNames[-1] ?? "Detected" }
                            ?? "Not enough photos yet",
                        selected: session.library.homeOverride == nil
                    ) { session.library.homeOverride = nil }
                    ForEach(Array(session.library.homeCandidates.enumerated()), id: \.offset) { i, c in
                        choice(
                            homeNames[i] ?? String(format: "%.3f, %.3f", c.point.lat, c.point.lon),
                            detail: "\(c.count) night photos",
                            selected: session.library.homeOverride == c.point
                        ) { session.library.homeOverride = c.point }
                    }
                }

                if !session.isSample {
                    section("Trusted certificates") {
                        if pins.isEmpty {
                            Text("No self-signed certificates trusted.").font(.footnote).foregroundStyle(
                                Tokens.textSecondary)
                        }
                        ForEach(pins.keys.sorted(), id: \.self) { host in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(host).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                    Text(pins[host] ?? "").font(.caption2.monospaced()).foregroundStyle(
                                        Tokens.textTertiary
                                    )
                                    .lineLimit(1).truncationMode(.middle)
                                }
                                Spacer()
                                Button("Remove", role: .destructive) {
                                    TrustStore.shared.remove(host: host)
                                    pins = TrustStore.shared.allPins
                                }
                                .frame(minHeight: 44)
                            }
                        }
                    }
                }

                section("Library") {
                    Button {
                        router.push(.trash)
                    } label: {
                        navRow("Trash", "trash")
                    }.buttonStyle(.plain)
                    Button {
                        Task {
                            await session.pipeline.clearAll(); await TripMapArt.shared.clear(); cacheCleared = true
                        }
                    } label: {
                        navRow(cacheCleared ? "Image cache cleared" : "Clear image cache", "internaldrive")
                    }
                    .buttonStyle(.plain)
                }

                if !SpellID.shelved.contains(.play) {
                    section("Echoes") {
                        Toggle("Use cellular data", isOn: $network.allowEchoesCellular)
                            .font(.subheadline.weight(.semibold))
                            .tint(app.ambient.accent)
                            .frame(minHeight: Tokens.tapTarget)
                        Text("Echoes downloads videos to listen for sounds.")
                            .font(.footnote).foregroundStyle(Tokens.textSecondary)
                    }
                }

                section("About") {
                    info("SpellBook", app.appVersion)
                    if let history = WhatsNew.history(for: app.appVersion) {
                        Button {
                            update = app.takeUpdate() ?? history
                        } label: {
                            navRow("What's new", "sparkles")
                        }
                        .buttonStyle(.plain)
                    }
                    Text("SpellBook is an independent app, not affiliated with Immich or FUTO.")
                        .font(.footnote).foregroundStyle(Tokens.textSecondary)
                }

                if devUnlocked {
                    section("Developer") {
                        if !SpellID.shelved.contains(.play) {
                            Button {
                                router.push(.echoesSounds)
                            } label: {
                                navRow("Echoes sounds", SpellLore.emblem(.play))
                            }
                            .buttonStyle(.plain)
                        }
                        Button {
                            router.push(.daydreamStats)
                        } label: {
                            navRow("Daydream test", "stopwatch")
                        }
                        .buttonStyle(.plain)
                        Button("Hide Developer") {
                            devUnlocked = false; versionTaps = 0
                        }.font(.footnote).foregroundStyle(Tokens.textSecondary).frame(minHeight: 44)
                    }
                }

                Button(role: .destructive) {
                    confirmSignOut = true
                } label: {
                    Text(leaveTitle).font(.headline).foregroundStyle(Color(hex: 0xFF8A80))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .glassCapsule(fill: 0.08)
                }
                .buttonStyle(.plain)
            }
            .padding(20)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .background(AmbientBackground(intensity: 0.6))
        .toolbarBackground(.hidden, for: .navigationBar)
        .sheet(item: $update) { history in
            WhatsNewSheet(history: history)
                .environment(session)
        }
        .alert("\(leaveTitle)?", isPresented: $confirmSignOut) {
            Button(leaveTitle, role: .destructive) { app.signOut() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                session.isSample
                    ? "What you changed here is forgotten." : "Your API key will be removed from this device.")
        }
        .task { if !session.isSample { await checkPermissions() } }
        .task {
            if let h = session.library.detectedHome,
                let r = try? await session.client.reverseGeocode(lat: h.lat, lon: h.lon)
            {
                homeNames[-1] = [r.city, r.country].compactMap { $0 }.joined(separator: ", ")
            }
            for (i, c) in session.library.homeCandidates.enumerated() {
                if let r = try? await session.client.reverseGeocode(lat: c.point.lat, lon: c.point.lon) {
                    homeNames[i] = [r.city, r.state].compactMap { $0 }.joined(separator: ", ") + " · \(i + 1)"
                }
            }
        }
    }

    private var leaveTitle: String { session.isSample ? "Leave sample photos" : "Sign out" }

    @ViewBuilder private var syncStatus: some View {
        switch app.sync.problem {
        case .full:
            Text("iCloud storage for SpellBook is full. New changes stay on this device.")
                .font(.footnote).foregroundStyle(Tokens.textSecondary)
        case .newerVersion:
            Text("Another device has a newer SpellBook. Update this one to sync.")
                .font(.footnote).foregroundStyle(Tokens.textSecondary)
        case nil:
            if let date = app.sync.lastReceived {
                TimelineView(.everyMinute) { _ in
                    info("Last change received", date.formatted(.relative(presentation: .named)))
                }
            } else {
                Text("Nothing received yet").font(.footnote).foregroundStyle(Tokens.textSecondary)
            }
        }
    }

    /// Probes every permission the app uses (side-effect free; see `KeyPermission`).
    private func checkPermissions() async {
        checkingPermissions = true
        permissions = await session.client.permissionStatus()
        checkingPermissions = false
    }

    @ViewBuilder private var permissionSummary: some View {
        let missing = KeyPermission.all.filter { permissions[$0.id] == .missing }
        let unknown = KeyPermission.all.filter { permissions[$0.id] == .unknown }
        if permissions.isEmpty {
            EmptyView()
        } else if !missing.isEmpty {
            Text(
                "Red permissions are missing, so those features won't work. Add them to the key in Immich web › Account Settings › API Keys, then check again."
            )
            .font(.footnote).foregroundStyle(Tokens.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        } else if !unknown.isEmpty {
            Text("Couldn't check some permissions. Check your connection and try again.")
                .font(.footnote).foregroundStyle(Tokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Label("This key has every permission SpellBook uses.", systemImage: "checkmark.seal.fill")
                .font(.footnote).foregroundStyle(Color(hex: 0x30D158))
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).capsLabel()
            VStack(alignment: .leading, spacing: 10) { c() }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glass(cornerRadius: 22, fill: 0.08)
        }
    }

    private func info(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(k).font(.subheadline).foregroundStyle(Tokens.textSecondary)
            Spacer(minLength: 12)
            Text(v).font(.subheadline.weight(.medium)).foregroundStyle(.white).multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
        .frame(minHeight: 32)
        .contentShape(Rectangle())
    }

    private func choice(_ title: String, detail: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Text(detail).font(.caption).foregroundStyle(Tokens.textSecondary)
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle").foregroundStyle(
                    selected ? session.ambient.accent : Tokens.textTertiary)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func navRow(_ title: String, _ icon: String) -> some View {
        HStack {
            Image(systemName: icon).frame(width: 22)
            Text(title).font(.subheadline.weight(.semibold))
            Spacer()
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Tokens.textTertiary)
        }
        .foregroundStyle(.white)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}
