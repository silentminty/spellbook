import SwiftUI

struct PaletteView: View {
    let initialYear: Int

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var browsedYear: Int?
    @State private var loaded: LoadedPalette?
    @State private var selected = PalettePageLayout.labelIndex
    @State private var sharedImage: UIImage?
    @State private var showsWall = false
    @State private var wallEntryChip = PalettePageLayout.labelIndex
    @State private var wallHang: WallHang?
    @State private var flightAnchor = PhotoFlightAnchor()
    @Environment(\.stackSection) private var stackSection

    private var year: Int { browsedYear ?? initialYear }
    /// Until it has built its own, the page shows the year as the tile that opened it.
    private var model: SpellPalette? {
        loaded?.page ?? router.palettePicture.flatMap { $0.year == initialYear ? $0 : nil }
    }
    private var page: SpellPalette? { model?.year == year ? model : nil }

    private nonisolated struct LoadedPalette: Sendable {
        /// Stays the same while the page does, so a refresh that changes nothing leaves the wall alone.
        let id: UUID
        let page: SpellPalette
        let request: BuildRequest
    }

    fileprivate struct WallRequest: Hashable {
        let pageID: UUID
        let height: Int
    }

    @Observable fileprivate final class WallHang {
        let request: WallRequest
        let layout: PaletteWallLayout
        let initialX: CGFloat
        let initialY: CGFloat
        let state = GalleryWallState()
        var zoom: CGFloat

        init(request: WallRequest, layout: PaletteWallLayout, x: CGFloat, y: CGFloat, zoom: CGFloat) {
            self.request = request
            self.layout = layout
            initialX = x
            initialY = y
            self.zoom = zoom
            state.centerX = x
            state.scrollY = y
        }
    }

    private nonisolated struct BuildRequest: Equatable, Sendable {
        let revision: Int
        let removed: Set<String>
        let favorites: [String: Bool]
        let year: Int
        let dayKey: Int
    }

    var body: some View {
        let request = BuildRequest(
            revision: session.library.revision, removed: session.actions.removedIDs,
            favorites: session.actions.favoriteOverrides, year: year,
            dayKey: LocalClock.dayKey(SpellDeckView.today()))
        ZStack {
            if showsWall {
                wallPage(for: request).transition(.opacity)
            } else {
                Group {
                    if GalleryWallOption.isAvailable { padFanPage } else { fanPage }
                }
                .transition(.opacity)
            }
        }
        .background { AmbientBackground() }
        .toolbar(.hidden, for: .navigationBar)
        .pageTransition(reduceMotion: reduceMotion)
        .onAppear {
            router.tileSceneFlight?.arrive(at: flightAnchor)
            guard loaded == nil, let page else { return }
            selected = PalettePageLayout.initialChip(year: page.year, today: SpellDeckView.today())
        }
        .task(id: request) { await rebuild(request) }
        .debugFlight { if let shownMonth { openMonth(shownMonth) } }
        .sheet(isPresented: Binding(get: { sharedImage != nil }, set: { if !$0 { sharedImage = nil } })) {
            ShareSheet(items: sharedImage.map { [$0] } ?? []).presentationDetents([.medium, .large])
        }
    }

    private var fanPage: some View {
        ScrollView {
            VStack(spacing: 18) {
                heading
                    .frame(maxWidth: 600)
                if let page {
                    PaletteFan(page: page, selected: selected, flightAnchor: flightAnchor, select: select)
                        .frame(maxWidth: 600)
                    PaletteDetails(page: page, selected: selected)
                        .id(selected)
                        .transition(.opacity)
                        .frame(maxWidth: 600)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 220)
                        .accessibilityLabel("Loading palette")
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 16)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { fanBottomBar }
        .scrollIndicators(.hidden)
    }

    /// The month's photos stand beside the fan on a wide page, and below it on a tall one.
    private var padFanPage: some View {
        GeometryReader { geometry in
            let size = geometry.size
            if PalettePageLayout.usesSidePanel(size) {
                HStack(spacing: 0) {
                    let width = size.width - PalettePageLayout.panelWidth
                    ScrollView {
                        padFan(width: width, height: size.height - PalettePageLayout.chromeHeight)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.hidden)
                    .safeAreaInset(edge: .bottom, spacing: 0) { fanBottomBar }
                    .frame(width: width)
                    sidePanel
                }
            } else {
                ScrollView {
                    VStack(spacing: 24) {
                        padFan(
                            width: size.width,
                            height: size.height - PalettePageLayout.chromeHeight - PalettePageLayout.photosPeek)
                        if let page {
                            PaletteDetails(page: page, selected: selected, photosWidth: max(1, size.width - 48))
                                .id(selected)
                                .transition(.opacity)
                                .padding(.horizontal, 24)
                                .padding(.vertical, 20)
                                .background {
                                    // On past the last photo, so the panel always reaches the bottom of the screen.
                                    PalettePanelPaint(page: page, selected: selected, edge: .bottom)
                                        .padding(.bottom, -2000)
                                }
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .safeAreaInset(edge: .bottom, spacing: 0) { fanBottomBar }
            }
        }
        .background { monthKeys }
    }

    private func padFan(width: CGFloat, height: CGFloat) -> some View {
        VStack(spacing: 18) {
            heading.padding(.horizontal, 24)
            if let page {
                PaletteFan(page: page, selected: selected, flightAnchor: flightAnchor, select: select)
                    .frame(width: PaletteFanLayout.width(fitting: CGSize(width: width - 32, height: height)))
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 220)
                    .accessibilityLabel("Loading palette")
            }
        }
        .frame(width: width)
        .padding(.top, 12)
    }

    private var sidePanel: some View {
        ZStack {
            if let page {
                ScrollView {
                    PaletteDetails(
                        page: page, selected: selected, photosWidth: PalettePageLayout.panelWidth - 36
                    )
                    .padding(.horizontal, 18)
                    .padding(.vertical, 20)
                }
                .scrollIndicators(.hidden)
                .id(selected)
                .transition(.opacity)
            }
        }
        .frame(width: PalettePageLayout.panelWidth)
        .frame(maxHeight: .infinity)
        .background {
            if let page {
                PalettePanelPaint(page: page, selected: selected, edge: .trailing).ignoresSafeArea()
            }
        }
    }

    /// The arrow keys walk the chips as they lie in the fan.
    private var monthKeys: some View {
        Group {
            Button("Previous month") { step(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("Next month") { step(1) }.keyboardShortcut(.rightArrow, modifiers: [])
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func step(_ direction: Int) {
        guard let page, let next = PalettePageLayout.chip(after: selected, step: direction, in: page) else { return }
        select(next)
    }

    private func wallPage(for build: BuildRequest) -> some View {
        VStack(spacing: 0) {
            heading
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background {
                    if let hang = wallHang {
                        PaletteWallHeaderPaint(
                            layout: hang.layout, state: hang.state, initialX: hang.initialX, zoom: hang.zoom)
                    }
                }

            Rectangle().fill(LivePortraitGalleryStyle.gilt).frame(height: 4)
                .accessibilityHidden(true)

            GeometryReader { geometry in
                let current = loaded.flatMap { $0.page.year == year ? $0 : nil }
                let request = current.map { WallRequest(pageID: $0.id, height: Int(geometry.size.height.rounded())) }
                ZStack {
                    if let hang = wallHang {
                        wallFrames(
                            hang, viewport: geometry.size,
                            canOpen: hang.request.pageID == current?.id && current?.request == build
                        )
                        .id(hang.request)
                        .transition(.opacity)
                    } else {
                        ProgressView().accessibilityLabel("Hanging palette")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .task(id: request) {
                    if let request, let current { await hangWall(request, page: current.page) }
                }
            }

            HStack(spacing: 8) {
                BackOrb()
                if let hang = wallHang {
                    PaletteWallDabs(layout: hang.layout, state: hang.state)
                        .disabled(hang.layout.year != year)
                        .allowsHitTesting(hang.layout.year == year)
                } else {
                    Spacer(minLength: 0)
                }
                allPhotosOrb
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background { Color(hex: 0x211A16).ignoresSafeArea(edges: .bottom) }
        }
    }

    private func wallFrames(_ hang: WallHang, viewport: CGSize, canOpen: Bool) -> some View {
        @Bindable var hang = hang
        let layout = hang.layout
        let height = CGFloat(hang.request.height)
        return LivePortraitGalleryWall(
            layout: layout.wall, maxZoom: layout.wall.maxZoom(height: height),
            zoom: $hang.zoom, state: hang.state, viewport: viewport,
            initialWallX: hang.initialX, initialScrollY: hang.initialY,
            playback: nil, spotlightFrame: layout.spotlightFrame(at:),
            frameContent: { index in
                let photo = layout.photos[index]
                return .init(asset: photo.asset, label: photo.label, accessibilityLabel: photo.asset.accessibilityLabel)
            },
            onTap: { index, _ in
                let photo = layout.photos[index]
                guard canOpen, !session.actions.removedIDs.contains(photo.asset.id),
                    let month = layout.sections[photo.month].painted
                else { return }
                router.openViewer(photo.asset, in: month.assets)
            }
        ) { geometry in
            PaletteWallBackdrop(layout: layout, geometry: geometry, canOpen: canOpen, openMonth: openMonth)
        }
    }

    private func hangWall(_ request: WallRequest, page: SpellPalette) async {
        guard request.height >= 12, wallHang?.request != request else { return }
        let height = CGFloat(request.height)
        let layout = await Task.detached(priority: .userInitiated) {
            PaletteWallLayout(page: page, height: height)
        }.value
        guard !Task.isCancelled, showsWall, request.pageID == loaded?.id, layout.year == year else { return }
        let previous = wallHang.flatMap { $0.layout.year == year ? $0 : nil }
        let entry = layout.entryMonth(fromFan: wallEntryChip, today: SpellDeckView.today())
        let x =
            previous.flatMap { layout.position(matching: $0.state.centerX, in: $0.layout) }
            ?? entry.flatMap { layout.target(for: $0) } ?? 0
        let zoom = min(previous?.zoom ?? 1, layout.wall.maxZoom(height: height))
        let y = min(previous?.state.scrollY ?? 0, height * max(0, zoom - 1))
        withAnimation(Motion.fade) {
            wallHang = WallHang(request: request, layout: layout, x: x, y: y, zoom: zoom)
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: "\(year) palette")
                .titleStyle(52)
                .accessibilityAddTraits(.isHeader)
            // On the wall, the last year's lines hold their space while the next year loads, so the wall doesn't jump.
            if let stats = (page ?? (showsWall ? model : nil))?.stats {
                Group {
                    Text(palettePhotoCount(stats.count))
                        .font(.subheadline.weight(.semibold))
                    if let first = stats.first {
                        Text(SpellSubtitle.yearFirst(first))
                            .font(.subheadline)
                            .foregroundStyle(Tokens.textSecondary)
                    }
                }
                .opacity(page == nil ? 0 : 1)
                .accessibilityHidden(page == nil)
            }
        }
        .frame(maxWidth: .infinity, minHeight: Tokens.tapTarget, alignment: .leading)
        // Where there is a wall, its paint dabs take the bottom bar, so the years stay up here.
        .padding(.top, GalleryWallOption.isAvailable ? 44 : 0)
        .overlay(alignment: .top) {
            HStack(spacing: 8) {
                if GalleryWallOption.isAvailable { modeSwitch }
                Spacer(minLength: 0)
                if GalleryWallOption.isAvailable { yearPill }
                shareButton
            }
        }
    }

    private var modeSwitch: some View {
        HStack(spacing: 2) {
            segment("Fan", wall: false)
            segment("Wall", wall: true)
        }
        .padding(.horizontal, 3)
        .glassCapsule(fill: 0.12)
    }

    private func segment(_ title: String, wall: Bool) -> some View {
        let active = showsWall == wall
        return Button {
            switchMode(toWall: wall)
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 10)
                .frame(minWidth: Tokens.tapTarget, minHeight: Tokens.tapTarget)
                .background(.white.opacity(active ? 0.20 : 0), in: Capsule())
                .contentShape(Rectangle())
        }
        .foregroundStyle(.white.opacity(active ? 1 : 0.72))
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func switchMode(toWall wall: Bool) {
        guard showsWall != wall else { return }
        Haptics.tick()
        withAnimation(Motion.fade) {
            if wall {
                wallEntryChip = page == nil ? PalettePageLayout.labelIndex : selected
            } else {
                if let hang = wallHang, hang.layout.year == year,
                    let month = hang.layout.month(at: hang.state.centerX)
                {
                    selected = month
                }
                wallHang = nil
            }
            showsWall = wall
        }
    }

    /// Arrows step to the next older (left) or newer (right) year that has photos.
    private var yearPill: some View {
        let years = model?.availableYears ?? []
        let older = PalettePageLayout.adjacentYear(year, in: years, older: true)
        let newer = PalettePageLayout.adjacentYear(year, in: years, older: false)
        return HStack(spacing: 0) {
            yearArrow("chevron.left", to: older)
            Text(verbatim: String(year))
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
            yearArrow("chevron.right", to: newer)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.white)
        .frame(minHeight: Tokens.tapTarget)
        .glassCapsule(fill: 0.12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Year")
        .accessibilityValue(String(year))
        .accessibilityHint("Swipe up or down to change the year")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: if let newer { showYear(newer) }
            case .decrement: if let older { showYear(older) }
            @unknown default: break
            }
        }
    }

    private func yearArrow(_ symbol: String, to target: Int?) -> some View {
        Button {
            if let target { showYear(target) }
        } label: {
            Image(systemName: symbol)
                .font(.caption.weight(.bold))
                .frame(width: Tokens.tapTarget, height: Tokens.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(target == nil)
        .opacity(target == nil ? 0.3 : 1)
    }

    private func showYear(_ target: Int) {
        Haptics.tick()
        withAnimation(reduceMotion ? Motion.fade : Motion.snappy) {
            wallEntryChip = PalettePageLayout.labelIndex
            browsedYear = target
        }
    }

    private var fanBottomBar: some View {
        Color.clear.frame(height: 56)
            .overlay(alignment: .leading) { BackOrb(action: backAction) }
            .overlay(alignment: .trailing) { allPhotosOrb }
            .overlay { if !GalleryWallOption.isAvailable { yearPill } }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
    }

    /// Nil leaves as any page does.
    private var backAction: (() -> Void)? {
        guard stackSection == .home else { return nil }
        return { backToTile() }
    }

    /// The fan folds up into the tile's.
    private func backToTile() {
        router.leave(.colorOfYear, from: flightAnchor, reduceMotion: reduceMotion) { _ in
            page.map {
                PaletteFlightFan.scene($0, today: SpellDeckView.today(), selected: selected, session: session)
            }
        }
    }

    private func openMonth(_ date: Date) {
        Haptics.tick()
        withAnimation(reduceMotion ? Motion.fade : Motion.snappy) { router.openAllPhotos(inMonth: date) }
    }

    /// The month being looked at. With the year's own chip pulled out, its newest month with photos.
    private var shownMonth: Date? {
        guard let page else { return nil }
        let month: Int? =
            if showsWall {
                wallHang.flatMap { $0.layout.year == year ? $0.layout.month(at: $0.state.centerX) : nil }
            } else {
                page.months.indices.contains(selected) ? selected : nil
            }
        let newest = page.months.lastIndex { if case .painted = $0 { true } else { false } }
        return (month ?? newest).map { LocalClock.date(year: year, month: $0 + 1) }
    }

    private var allPhotosOrb: some View {
        TimelineOrb(label: "All photos") {
            if let shownMonth { openMonth(shownMonth) }
        }
        .disabled(page == nil)
        .opacity(page == nil ? 0.45 : 1)
    }

    private var shareButton: some View {
        Button {
            guard let page else { return }
            Haptics.tap()
            sharedImage = PaletteShareCard.image(for: page)
        } label: {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: Tokens.tapTarget, height: Tokens.tapTarget)
                .glassCapsule(fill: 0.12)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(page == nil)
        .opacity(page == nil ? 0.45 : 1)
        .accessibilityLabel("Share \(String(year)) palette")
    }

    private func select(_ chip: Int) {
        guard selected != chip else { return }
        Haptics.tick()
        withAnimation(reduceMotion ? Motion.fade : Motion.spring) { selected = chip }
    }

    private func rebuild(_ request: BuildRequest) async {
        let assets = session.library.assets
        let today = LocalClock.dateFromDayKey(request.dayKey)
        let current = loaded
        let worker = Task.detached(priority: .userInitiated) { () -> LoadedPalette? in
            let visible =
                request.removed.isEmpty && request.favorites.isEmpty
                ? assets
                : assets.compactMap { asset in
                    guard !request.removed.contains(asset.id) else { return nil }
                    guard let favorite = request.favorites[asset.id], asset.isFavorite != favorite else { return asset }
                    var updated = asset
                    updated.isFavorite = favorite
                    return updated
                }
            guard !Task.isCancelled else { return nil }
            let page = SpellPalette.build(visible, year: request.year, today: today)
            let id = current.flatMap { $0.page == page ? $0.id : nil } ?? UUID()
            return LoadedPalette(id: id, page: page, request: request)
        }
        let updated = await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
        guard !Task.isCancelled, let updated, updated.page.year == year else { return }
        if model?.year != updated.page.year {
            selected = PalettePageLayout.initialChip(year: updated.page.year, today: today)
        }
        loaded = updated
    }

}

private struct PaletteDetails: View {
    let page: SpellPalette
    let selected: Int
    /// Set on iPad: all the photos in a grid this wide, in place of the strip.
    var photosWidth: CGFloat?

    @Environment(Router.self) private var router
    @ScaledMetric(relativeTo: .body) private var tileSize: CGFloat = 64

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if selected == PalettePageLayout.labelIndex {
                Text(verbatim: "\(page.year) in numbers").sectionTitleStyle()
                stats
                if let photosWidth { standouts(width: photosWidth) }
            } else {
                let month = LocalClock.string(LocalClock.date(year: page.year, month: selected + 1), .monthLong)
                VStack(alignment: .leading, spacing: 4) {
                    Text(month).sectionTitleStyle()
                    switch page.months[selected] {
                    case .painted(let painted):
                        Text(
                            ([palettePhotoCount(painted.count), favorites(painted.favoriteCount)] + [
                                painted.topCities.joined(separator: ", ")
                            ])
                            .filter { !$0.isEmpty }.joined(separator: " · ")
                        )
                        .font(.subheadline.weight(.semibold))
                        Text(source(painted.standout)).font(.subheadline).foregroundStyle(Tokens.textSecondary)
                    case .empty:
                        Text("Unpainted · No photos in \(month)").foregroundStyle(Tokens.textSecondary)
                    case .ahead:
                        Text("Not yet").foregroundStyle(Tokens.textSecondary)
                    }
                }
                if case .painted(let painted) = page.months[selected] {
                    if let photosWidth {
                        PalettePhotoGrid(
                            photos: PalettePageLayout.standoutFirst(painted), width: photosWidth, hero: true
                        ) { router.openViewer($0, in: painted.assets) }
                    } else {
                        photos(painted)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// One photo for each painted month: the ones the chips take their colors from.
    private func standouts(width: CGFloat) -> some View {
        let months = page.months.enumerated().compactMap { index, month -> (name: String, asset: Asset)? in
            guard case .painted(let painted) = month else { return nil }
            return (LocalClock.calendar.shortMonthSymbols[index], painted.standout.asset)
        }
        let assets = months.map(\.asset)
        return VStack(alignment: .leading, spacing: 10) {
            Text("The photos behind the colors").font(.subheadline.weight(.semibold))
            PalettePhotoGrid(photos: assets, width: width, tags: months.map(\.name)) {
                router.openViewer($0, in: assets)
            }
        }
        .padding(.top, 6)
    }

    private func favorites(_ count: Int) -> String {
        "\(count.formatted()) \(count == 1 ? "favorite" : "favorites")"
    }

    private func source(_ standout: SpellPalette.Standout) -> String {
        let asset = standout.asset
        switch standout.reason {
        case .favorite:
            let date = LocalClock.string(asset.localDate, .dayMonth)
            let location = asset.city.flatMap { $0.isEmpty ? nil : ", \($0)" } ?? ""
            return "Colors from a favorite · \(date)\(location)"
        case .busiestDay(let date):
            return "Colors from \(LocalClock.string(date, .dayMonth)), the busiest day"
        case .newest:
            return "Newest photo · \(LocalClock.string(asset.localDate, .dayMonth))"
        }
    }

    private func photos(_ month: SpellPalette.PaintedMonth) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(PalettePageLayout.photoStrip(for: month)) { asset in
                    Button {
                        router.openViewer(asset, in: month.assets)
                    } label: {
                        AssetTile(asset: asset, size: max(Tokens.tapTarget, tileSize), radius: 8)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(asset.accessibilityLabel)
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var statColumns: [GridItem] {
        guard let photosWidth else { return [GridItem(.adaptive(minimum: 142), spacing: 8)] }
        // Six tiles: only rows of the same length.
        return Array(
            repeating: GridItem(.flexible(), spacing: 8), count: photosWidth >= 900 ? 6 : photosWidth >= 480 ? 3 : 2)
    }

    private var stats: some View {
        LazyVGrid(columns: statColumns, spacing: 8) {
            ForEach(Array(page.stats.tiles.enumerated()), id: \.offset) { _, item in tile(item.title, item.value) }
        }
    }

    private func tile(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            Text(value).font(.headline).monospacedDigit()
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }
}

func palettePhotoCount(_ count: Int) -> String {
    "\(count.formatted()) \(count == 1 ? "photo" : "photos")"
}
