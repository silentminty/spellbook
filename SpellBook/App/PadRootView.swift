import SwiftUI

/// iPad: NavigationSplitView with a glass sidebar, the content column, and an
/// inspector for the selected asset.
struct PadRootView: View {
    let hasAtlasData: Bool

    @Environment(Router.self) private var router
    @State private var atlasCamera = AtlasView.CameraStorage()
    @State private var visibility: NavigationSplitViewVisibility = .all

    private var showsSearch: Bool {
        switch router.paths[router.section]?.last {
        case .yearsAgoToday, .palette, .livePortraits, .trips, .lastTrip, .spin, .byHeart, .atlas,
            .atlasAt,
            .atlasPhotos, .allFavorites, .people, .personYear, .play, .echoesPreview:
            false
        default:
            router.section != .search && router.section != .atlas && router.section != .people
                && router.section != .play
        }
    }

    var body: some View {
        @Bindable var router = router
        NavigationSplitView(columnVisibility: $visibility) {
            Sidebar(hasAtlasData: hasAtlasData)
                .navigationSplitViewColumnWidth(Tokens.sidebarWidth)
                .toolbar(.hidden, for: .navigationBar)
        } detail: {
            NavigationStack(path: router.path(router.section)) {
                SectionRoot(section: router.section, atlasCamera: atlasCamera)
                    .navigationDestination(for: Route.self) { RouteDestination(route: $0) }
            }
            .environment(\.stackSection, router.section)
            .id(router.section)
            .overlay(alignment: .topTrailing) {
                if showsSearch && router.selectedAssetForInspector == nil && !router.arrangingHome {
                    Button {
                        router.openSearch()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                            Text("Search").font(.subheadline.weight(.semibold))
                            Text("⌘F").font(.caption.weight(.bold)).foregroundStyle(Tokens.textTertiary)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .liquidGlass(in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut("f", modifiers: .command)
                    .padding(.top, 14).padding(.trailing, 20)
                    .accessibilityLabel("Search")
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
    }
}

extension View {
    /// iPad: details of the selected photo, beside a grid that sets `selectedAssetForInspector`. It goes on the page
    /// that has the grid. Around the navigation stack or the split view, a page pushed over another never appears.
    func assetInspector() -> some View { modifier(AssetInspector()) }
}

private struct AssetInspector: ViewModifier {
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var hSize

    func body(content: Content) -> some View {
        if hSize == .regular {
            content.inspector(
                isPresented: Binding(
                    get: { router.selectedAssetForInspector != nil },
                    set: { if !$0 { router.selectedAssetForInspector = nil } })
            ) {
                if let a = router.selectedAssetForInspector {
                    InspectorDetails(asset: a)
                        .inspectorColumnWidth(min: 280, ideal: 320, max: 380)
                }
            }
            // The selection goes with its page; left behind, it would keep Search hidden on the next one.
            .onDisappear { router.selectedAssetForInspector = nil }
        } else {
            content
        }
    }
}

/// Loads detail + faces for the inspector.
struct InspectorDetails: View {
    let asset: Asset
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @State private var detail: AssetDTO?
    @State private var faces: [FaceDTO] = []

    var body: some View {
        VStack(spacing: 0) {
            AssetImage(id: asset.id, thumbhash: asset.thumbhash, size: .preview, contentMode: .fit)
                .frame(maxHeight: 240)
                .padding(16)
                .onTapGesture { router.openViewer(asset, in: session.timeline) }
            AssetDetailsView(asset: asset, detail: detail, faces: faces) { router.openPeople($0) }
        }
        .background(Tokens.ground.opacity(0.85))
        .task(id: asset.id) {
            detail = try? await session.client.asset(asset.id)
            faces = (try? await session.client.faces(assetId: asset.id)) ?? []
        }
    }
}

struct Sidebar: View {
    let hasAtlasData: Bool

    @Environment(Router.self) private var router
    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var app

    private var main: [AppSection] {
        SidebarSections.visible(
            showsPeople: DialSections.showsPeople(
                loaded: session.people.loaded, namedCount: session.people.named.count),
            showsAtlas: hasAtlasData, showsEchoes: session.echoes.spellAvailability.isAvailable)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                // Server
                HStack(spacing: 10) {
                    ZStack {
                        Circle().fill(session.ambient.accent)
                        Image(systemName: "photo.stack.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(
                            .black)
                    }
                    .frame(width: 36, height: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(session.serverName).font(.headline).foregroundStyle(.white).lineLimit(1)
                        Text(session.user?.name ?? "Immich").font(.caption).foregroundStyle(Tokens.textSecondary)
                    }
                }
                .padding(.top, 8)

                VStack(spacing: 2) {
                    ForEach(main) { s in row(s.title, s.icon, selected: router.section == s) { router.go(s) } }
                }

                if !session.people.top4.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("People").capsLabel()
                        HStack(spacing: -8) {
                            ForEach(session.people.ranked.prefix(6)) { p in
                                Button {
                                    router.showPeopleSection(p.id)
                                } label: {
                                    PersonAvatar(personId: p.id, size: 40).overlay(
                                        Circle().strokeBorder(Tokens.ground, lineWidth: 2))
                                }
                                .buttonStyle(.plain)
                                .hoverEffect(.lift)
                                .accessibilityLabel(p.displayName)
                            }
                        }
                    }
                }

                if !session.search.recents.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Recent searches").capsLabel()
                        ForEach(session.search.recents.prefix(4), id: \.self) { q in
                            row(q, "clock.arrow.circlepath", selected: false) { router.openSearch(q) }
                        }
                    }
                }

                let trips = SidebarSections.recentTrips(session.trips.trips)
                if !trips.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Trips").capsLabel()
                        ForEach(trips) { t in
                            Button {
                                router.openSidebarTrip(t.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(t.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                    Text(t.label).font(.caption).foregroundStyle(Tokens.textSecondary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .padding(.horizontal, 10)
                                .background {
                                    if router.paths[router.section]?.last == .lastTrip(tripID: t.id) {
                                        RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.1))
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .hoverEffect(.highlight)
                        }
                    }
                }

                VStack(spacing: 2) {
                    row("Trash", "trash", selected: router.section == .trash) { router.go(.trash) }
                    row("Settings", "gearshape", selected: false) { router.push(.settings) }
                }

                HStack(spacing: 8) {
                    Circle().fill(
                        app.network.isOnline || session.isSample ? Color(hex: 0x30D158) : Color(hex: 0xFF9F0A)
                    ).frame(
                        width: 8, height: 8)
                    Text(
                        session.isSample
                            ? "On this device"
                            : app.network.isOnline
                                ? "Connected\(session.version.map { " · \($0.display)" } ?? "")" : "Offline"
                    )
                    .font(.caption.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
                }
                .accessibilityElement(children: .combine)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 24)
        }
        .background {
            ZStack {
                AmbientBackground(intensity: 0.5)
                Rectangle().fill(.ultraThinMaterial).opacity(0.6)
            }
            .ignoresSafeArea()
        }
        .task { session.library.ensureLoaded() }
    }

    private func row(_ title: String, _ icon: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 15, weight: .semibold)).frame(width: 22)
                Text(title).font(.body.weight(selected ? .bold : .medium)).lineLimit(1)
                Spacer()
            }
            .foregroundStyle(selected ? .black : .white)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background { if selected { Capsule().fill(.white) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
