import SwiftUI

/// The sign-in book carried on: a list of settings under it, and a page for each in the list's place.
struct SettingsView: View {
    private enum Focus: Hashable {
        case title, server
        case line(SettingsList.Item)
    }

    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(TileMotion.key) private var tileMotion = true
    @AppStorage("dev.unlocked") private var devUnlocked = false
    @State private var update: WhatsNew.History?
    @State private var permissions: [String: KeyPermission.Status] = [:]
    @State private var checking = false
    @State private var homeNames: [GeoPoint: HomeName] = [:]
    @State private var scrollPosition = ScrollPosition(edge: .top)
    /// What opened the last page, which gets the focus back.
    @State private var openedFrom: Focus?
    @AccessibilityFocusState private var focus: Focus?

    private var page: SettingsPage? { router.settingsPage }

    private var motion: Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.8, bounce: 0.15)
    }

    private var values: SettingsList.Values {
        let home = session.library.home
        let cloud: SettingsList.Cloud =
            switch app.sync.problem {
            case _ where !app.sync.enabled: .off
            case .full: .full
            case .newerVersion: .updateNeeded
            case nil: .inSync
            }
        return SettingsList.Values(
            userName: session.user?.name, host: session.serverName, isHTTP: session.serverURL.scheme == "http",
            isSample: session.isSample, permissions: permissions, hasHome: home != nil,
            homeCity: home.flatMap { homeNames[$0]?.city }, cloud: cloud, tileMotion: tileMotion,
            echoesCellular: SpellID.shelved.contains(.play) ? nil : app.network.allowEchoesCellular,
            appVersion: app.appVersion, hasWhatsNew: WhatsNew.history(for: app.appVersion) != nil,
            trashCount: session.trash.listedAt == nil ? nil : session.trash.totalCount, devUnlocked: devUnlocked)
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let layout = BookLayout.layout(window: size, regularWidth: sizeClass == .regular)
            let landscape = layout == .landscape
            let unit = BookLayout.unit(layout, in: size)
            // Signing out, the book goes back to where sign-in's cover has it, and everything else fades.
            let leaving = app.isSigningOut
            let book = BookLayout.placement(leaving ? .cover : page == nil ? .list : .page, layout, in: size)
            let values = values
            ZStack(alignment: .topLeading) {
                // In landscape the book stays put while the right side scrolls.
                if landscape {
                    ConnectBook(placement: book)
                }
                ScrollView {
                    ZStack(alignment: .top) {
                        if !landscape {
                            ConnectBook(placement: book)
                                .frame(width: size.width, height: 1)
                        }
                        column(values, layout: layout, window: size)
                            .padding(.horizontal, layout == .phone ? 24 : 0)
                            .padding(.bottom, 48)
                            .frame(maxWidth: landscape ? 450 * unit : layout == .portrait ? 520 * unit : 520)
                            .frame(maxWidth: .infinity, alignment: landscape ? .leading : .center)
                            .id(page)
                            .transition(.opacity)
                            .opacity(leaving ? 0 : 1)
                    }
                    .frame(maxWidth: .infinity)
                }
                .scrollPosition($scrollPosition)
                .padding(.leading, landscape ? BookLayout.point(650, 0, layout, in: size).x : 0)
                // In landscape the name stays under the book, also while a page is open.
                if landscape {
                    heading(values, size: 54)
                        .frame(width: 450 * unit)
                        // Read before the list, though it is drawn over it.
                        .accessibilitySortPriority(1)
                        .offset(
                            x: book.middle.x - 225 * unit, y: BookLayout.point(0, 540, layout, in: size).y
                        )
                        .opacity(leaving ? 0 : 1)
                }
            }
        }
        .ignoresSafeArea(.container, edges: .vertical)
        .background(Color(hex: 0x070121).ignoresSafeArea())
        .foregroundStyle(.white)
        .overlay(alignment: .topLeading) { backButton.opacity(app.isSigningOut ? 0 : 1) }
        .allowsHitTesting(!app.isSigningOut)
        .background {
            if page != nil {
                TileSwipeBack(action: close).accessibilityHidden(true)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .animation(motion, value: page)
        .animation(motion, value: app.isSigningOut)
        .onChange(of: app.isSigningOut) {
            // Outside landscape the book scrolls with the page.
            withAnimation(motion) { scrollPosition.scrollTo(edge: .top) }
        }
        .onChange(of: page) {
            scrollPosition.scrollTo(edge: .top)
            // In landscape the server line never left, so it doesn't appear again.
            if page == nil { Task { returnFocus(to: .server) } }
        }
        .sheet(item: $update) { history in
            WhatsNewSheet(history: history)
                .environment(session)
        }
        .task { if !session.isSample { await checkPermissions() } }
        .task(id: homePoints) { await nameHomes() }
    }

    // MARK: The list and the pages

    @ViewBuilder private func column(
        _ values: SettingsList.Values, layout: BookLayout.Layout, window: CGSize
    ) -> some View {
        let top = { (y: CGFloat) in BookLayout.point(0, y, layout, in: window).y }
        let unit = BookLayout.unit(layout, in: window)
        let nameSize: CGFloat = layout == .phone ? 40 : 54
        if let page {
            VStack(alignment: .leading, spacing: 18) {
                title(page.title(isSample: session.isSample), size: layout == .landscape ? 42 : 36)
                    .multilineTextAlignment(layout == .landscape ? .leading : .center)
                    .frame(maxWidth: .infinity, alignment: layout == .landscape ? .leading : .center)
                    .accessibilityFocused($focus, equals: .title)
                    .onAppear { focus = .title }
                content(page)
            }
            .padding(.top, top(layout == .landscape ? 118 : layout == .portrait ? 340 : 212))
        } else {
            VStack(spacing: 0) {
                if layout != .landscape {
                    let height = layout == .portrait ? top(590) - top(450) : top(362) - top(252)
                    heading(values, size: nameSize)
                        .frame(minHeight: height, alignment: .top)
                }
                lines(
                    values, height: max(Tokens.tapTarget, (layout == .phone ? 53 : 66) * unit),
                    font: layout == .phone ? .title2 : .title)
            }
            .padding(.top, top(layout == .landscape ? 142 : layout == .portrait ? 450 : 252))
        }
    }

    /// The name, and the server under it.
    private func heading(_ values: SettingsList.Values, size: CGFloat) -> some View {
        VStack(spacing: 4) {
            title(SettingsList.name(values), size: size)
            serverLine(SettingsList.serverLine(values))
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private func title(_ words: String, size: CGFloat) -> some View {
        Text(words).titleStyle(size)
            .accessibilityAddTraits(.isHeader)
    }

    private func serverLine(_ line: SettingsList.ServerLine) -> some View {
        Button {
            open(line.page, from: .server)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                switch line.mark {
                case .none: EmptyView()
                case .check: Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(hex: 0x30D158))
                case .cross: Image(systemName: "xmark.circle.fill").foregroundStyle(Color(hex: 0xFF6961))
                case .openLock: Image(systemName: "lock.open.fill").foregroundStyle(Color(hex: 0xFFD60A))
                }
                Text(line.text).foregroundStyle(Tokens.textSecondary)
            }
            .font(.subheadline)
            .padding(.horizontal, 12)
            .frame(minHeight: Tokens.tapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.mark == .check ? "\(line.text), the key opens everything" : line.text)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open(line.page, from: .server) }
        .accessibilityFocused($focus, equals: .server)
        .onAppear { returnFocus(to: .server) }
    }

    private func lines(_ values: SettingsList.Values, height: CGFloat, font: Font) -> some View {
        VStack(spacing: 0) {
            ForEach(SettingsList.lines(values)) { line in
                Button {
                    select(line.item)
                } label: {
                    HStack(spacing: 12) {
                        Text(line.title).font(font.weight(.light))
                        Spacer(minLength: 0)
                        Text(line.value).font(.body).foregroundStyle(Tokens.textSecondary)
                            .multilineTextAlignment(.trailing)
                    }
                    .padding(.vertical, 8)
                    .frame(minHeight: height)
                    .contentShape(Rectangle())
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Color(hex: 0xE8B65C).opacity(0.5)).frame(height: 1.5)
                    }
                }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .accessibilityFocused($focus, equals: .line(line.item))
                .onAppear { returnFocus(to: .line(line.item)) }
            }
        }
    }

    @ViewBuilder private func content(_ page: SettingsPage) -> some View {
        switch page {
        case .home: SettingsHomePage(names: homeNames)
        case .key:
            SettingsKeyPage(permissions: permissions, checking: checking) {
                // Cleared first, so that the marks come in again.
                permissions = [:]
                Task { await checkPermissions() }
            }
        case .cloud: SettingsCloudPage()
        case .motion: SettingsMotionPage()
        case .echoes: SettingsEchoesPage()
        case .smallPrint: SettingsSmallPrintPage()
        case .developer: SettingsDeveloperPage(close: close)
        case .signOut: SettingsSignOutPage(stay: close)
        }
    }

    // MARK: Going around

    private var backButton: some View {
        Button {
            if page == nil { dismiss() } else { close() }
        } label: {
            Image(systemName: "chevron.left").font(.headline)
                .frame(width: 44, height: 44)
                .background(.white.opacity(0.12), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .keyboardShortcut(.escape, modifiers: [])
        .accessibilityLabel("Back")
        .padding(.leading, 16).padding(.top, 8)
    }

    private func select(_ item: SettingsList.Item) {
        switch item {
        case .page(let page): open(page, from: .line(item))
        case .whatsNew: update = app.takeUpdate() ?? WhatsNew.history(for: app.appVersion)
        case .trash: router.push(.trash)
        }
    }

    private func open(_ page: SettingsPage, from source: Focus) {
        openedFrom = source
        router.settingsPage = page
    }

    private func close() {
        // Esc and the swipe stay in place while signing out, so that nothing else takes them.
        guard !app.isSigningOut else { return }
        router.settingsPage = nil
    }

    private func returnFocus(to source: Focus) {
        guard openedFrom == source else { return }
        openedFrom = nil
        focus = source
    }

    // MARK: What the server says

    /// Probes every permission the app uses (side-effect free; see `KeyPermission`).
    private func checkPermissions() async {
        checking = true
        permissions = await session.client.permissionStatus()
        checking = false
    }

    /// The detected home first, then the other places offered.
    private var homePoints: [GeoPoint] {
        [session.library.detectedHome].compactMap { $0 } + session.library.homeCandidates.map(\.point)
    }

    private func nameHomes() async {
        for point in homePoints where homeNames[point] == nil {
            guard let place = try? await session.client.reverseGeocode(lat: point.lat, lon: point.lon) else {
                continue
            }
            homeNames[point] = HomeName(city: place.city, region: place.state ?? place.country)
        }
    }
}

/// What a place offered as home is called.
struct HomeName: Equatable {
    var city: String?
    var region: String?

    var long: String? {
        let parts = [city, region].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}
