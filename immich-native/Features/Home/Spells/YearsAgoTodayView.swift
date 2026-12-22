import SwiftUI
import UIKit

struct YearsAgoTodayView: View {
    let today: Date
    let initialYear: Int?

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var content: Content?
    @State private var selection = SelectionModel()

    private nonisolated struct Content: Sendable {
        let page: Spells.YearsAgoTodayPage
        let jumpRows: [YearsAgoTodayJumpRow]
    }

    private struct LibraryRevision: Equatable {
        let revision: Int
        let removed: Set<String>
    }

    var body: some View {
        let revision = LibraryRevision(revision: session.library.revision, removed: session.actions.removedIDs)
        Group {
            if let content {
                YearsAgoTodayGrid(today: today, page: content.page, jumpRows: content.jumpRows,
                                 initialYear: initialYear, selection: selection, goHome: goHome)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .bottomLeading) {
                        HomeOrb(action: goHome).padding(.leading, 12).padding(.bottom, 6)
                    }
            }
        }
        .background { AmbientBackground() }
        .toolbar(.hidden, for: .navigationBar)
        .navigationTransition(reduceMotion ? AnyNavigationTransition(.crossFade) : AnyNavigationTransition(.automatic))
        .focusedSceneValue(\.selectionModel, selection)
        .task(id: revision) {
            let assets = session.library.assets
            let date = today
            let updated = await Task.detached {
                let visible = revision.removed.isEmpty ? assets : assets.filter { !revision.removed.contains($0.id) }
                let page = Spells.yearsAgoTodayPage(visible, today: date)
                return Content(page: page, jumpRows: page.sections.map(YearsAgoTodayJumpRow.init))
            }.value
            guard !Task.isCancelled else { return }
            content = updated
        }
    }

    private func goHome() {
        Haptics.tick()
        withAnimation(reduceMotion ? Motion.fade : Motion.snappy) { router.go(.home) }
    }
}

private struct YearsAgoTodayGrid: View {
    typealias Page = Spells.YearsAgoTodayPage

    let today: Date
    let page: Page
    let jumpRows: [YearsAgoTodayJumpRow]
    let initialYear: Int?
    let selection: SelectionModel
    let goHome: () -> Void

    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scroll = ScrollPosition(idType: Int.self, edge: .top)
    @State private var didHandleInitialScroll = false
    @State private var showsJump = false
    @State private var tileFrames = TileFrames()
    @GestureState private var painting = false
    @State private var paintAxis: Axis?
    @Namespace private var viewport

    private let gap = ZoomLevel.months.spacing
    private let bottomInset: CGFloat = 76

    var body: some View {
        ZStack {
            grid
                .overlay(alignment: .topTrailing) {
                    if selection.isSelecting {
                        SelectionActions(selection: selection)
                            .padding(.top, 4).padding(.trailing, 20)
                            .transition(.opacity)
                    }
                }
                .overlay(alignment: .bottom) { bottomBar }
                .accessibilityHidden(showsJump)
                .allowsHitTesting(!showsJump)
            if showsJump {
                YearsAgoTodayJumpList(rows: jumpRows, current: currentYear, onJump: jump, onClose: closeJumpList)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.96).combined(with: .opacity))
                    .zIndex(1)
            }
        }
        .animation(reduceMotion ? Motion.fade : Motion.spring, value: selection.isSelecting)
        .onKeyPress(.escape) {
            if showsJump { closeJumpList(); return .handled }
            guard selection.isSelecting else { return .ignored }
            selection.done()
            return .handled
        }
    }

    private var grid: some View {
        GeometryReader { geo in
            let isPad = UIDevice.current.userInterfaceIdiom == .pad
            let columns = ZoomLevel.days.columns(regular: isPad)
            let padding: CGFloat = isPad && geo.size.width >= 360 ? 20 : 10
            let tile = max(Tokens.tapTarget, floor((geo.size.width - padding * 2 - gap * CGFloat(columns - 1)) / CGFloat(columns)))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    heading
                        .onScrollVisibilityChange(threshold: 0.01) { isVisible in
                            // The date title is visible once the scroll view has laid out its content.
                            guard isVisible, !didHandleInitialScroll else { return }
                            didHandleInitialScroll = true
                            if let year = YearsAgoTodayNavigation.initialScrollYear(page.sections.map(\.year), requested: initialYear) {
                                withAnimation(nil) { scroll.scrollTo(id: year, anchor: .top) }
                            }
                        }
                    ForEach(page.sections, id: \.year) { section in
                        let isLastYear = section.year == page.sections.last?.year
                        YearsAgoTodayYear(
                            today: today, section: section, columns: columns, tile: tile, selection: selection,
                            tileFrames: tileFrames, viewport: viewport,
                            open: { router.openViewer($0, in: page.assets) }
                        )
                        // Even a short last section can align its header with the top of the viewport.
                        .frame(minHeight: isLastYear ? max(0, geo.size.height - bottomInset) : nil,
                               alignment: .topLeading)
                        .id(section.year)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, padding)
                .padding(.bottom, bottomInset)
            }
            .scrollPosition($scroll, anchor: .top)
            .scrollIndicators(.hidden)
            .coordinateSpace(.named(viewport))
            .simultaneousGesture(paintGesture, isEnabled: selection.isSelecting)
            .onChange(of: painting) {
                if !painting {
                    paintAxis = nil
                    selection.endPaint()
                }
            }
        }
    }

    private var currentYear: Int? {
        scroll.viewID(type: Int.self) ?? jumpRows.first?.year
    }

    private var bottomBar: some View {
        HStack(spacing: 10) {
            HomeOrb(action: goHome)
            Spacer(minLength: 0)
            if !jumpRows.isEmpty {
                JumpOrb(hint: "Shows the years on this page") {
                    Haptics.tick()
                    withAnimation(reduceMotion ? Motion.fade : Motion.spring) { showsJump = true }
                }
                TimelineOrb(action: openTimeline)
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
    }

    private func jump(to year: Int) {
        Haptics.tap()
        withAnimation(reduceMotion ? nil : Motion.snappy) { scroll.scrollTo(id: year, anchor: .top) }
        closeJumpList()
    }

    private func closeJumpList() {
        withAnimation(reduceMotion ? Motion.fade : Motion.snappy) { showsJump = false }
    }

    private func openTimeline() {
        guard let day = YearsAgoTodayNavigation.timelineDate(today: today, years: jumpRows.map(\.year), visibleYear: currentYear) else { return }
        Haptics.tick()
        withAnimation(reduceMotion ? Motion.fade : Motion.snappy) { router.openAllPhotos(on: day) }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(LocalClock.string(today, .dayMonthLong)).titleStyle()
                .accessibilityAddTraits(.isHeader)
            if page.sections.isEmpty {
                Text("No photos from this day in earlier years")
                    .font(.subheadline).foregroundStyle(Tokens.textSecondary)
            } else {
                Text(SpellSubtitle.yearsAgo(years: page.sections.count, photos: page.sections.reduce(0) { $0 + $1.assets.count }))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 12)
    }

    private var paintGesture: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named(viewport))
            .updating($painting) { _, active, _ in active = true }
            .onChanged { drag in
                if paintAxis == nil {
                    let t = CGPoint(x: drag.translation.width, y: drag.translation.height)
                    guard LibraryDragSelect.startsPainting(translation: t),
                          let id = tileFrames.asset(at: drag.startLocation) else {
                        paintAxis = .vertical
                        return
                    }
                    paintAxis = .horizontal
                    selection.beginPaint(at: id)
                }
                if paintAxis == .horizontal, let id = tileFrames.asset(at: drag.location) {
                    selection.paint(id)
                }
            }
    }
}

private struct YearsAgoTodayYear: View {
    let today: Date
    let section: Spells.YearsAgoTodayPage.Section
    let columns: Int
    let tile: CGFloat
    let selection: SelectionModel
    let tileFrames: TileFrames
    let viewport: Namespace.ID
    let open: (Asset) -> Void

    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var app
    @State private var heroOnScreen = false
    @State private var people: YearsAgoTodayPeopleStore.PeopleByAssetID?

    private let gap = ZoomLevel.months.spacing

    var body: some View {
        VStack(alignment: .leading, spacing: gap) {
            header
            if let cover = Spells.yearsAgoTodayCover(section.assets, peopleByAssetID: app.network.isOnline ? people : nil) {
                mosaic(cover: cover)
            }
        }
        .task(id: heroOnScreen && app.network.isOnline) {
            guard heroOnScreen, app.network.isOnline else { return }
            let result = await session.yearsAgoTodayPeople.people(today: today, years: [section.year])
            guard !Task.isCancelled else { return }
            people = result
        }
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: String(section.year)).titleStyle(MosaicGeometry.wordSize(first: false))
                Text(section.subtitle).font(.subheadline.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(section.year), \(section.subtitle), \(SpellSubtitle.photoCount(section.assets.count))")
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if selection.isSelecting {
                let allSelected = section.assets.allSatisfy { selection.contains($0.id) }
                Button(allSelected ? "Deselect" : "Select all") { selection.selectAll(section.assets.map(\.id)) }
                    .buttonStyle(GlassPillStyle())
                    .accessibilityHint("Photos from \(section.year)")
            }
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 5)
    }

    private func mosaic(cover: Asset) -> some View {
        let remaining = section.assets.filter { $0.id != cover.id }
        let sideColumns = columns - 2
        let firstBlockCount = sideColumns * 2
        return VStack(alignment: .leading, spacing: gap) {
            HStack(alignment: .top, spacing: gap) {
                ZStack {
                    photo(cover, size: tile * 2 + gap, hero: true)
                        .id(cover.id)
                        .transition(.opacity)
                }
                .animation(Motion.fade, value: cover.id)
                .onScrollVisibilityChange(threshold: 0.01) { heroOnScreen = $0 }
                tileRows(remaining.prefix(firstBlockCount), columns: sideColumns)
            }
            tileRows(remaining.dropFirst(firstBlockCount), columns: columns)
        }
    }

    private func tileRows(_ assets: ArraySlice<Asset>, columns: Int) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(tile), spacing: gap), count: columns),
                  alignment: .leading, spacing: gap) {
            ForEach(assets) { photo($0, size: tile) }
        }
    }

    private func photo(_ asset: Asset, size: CGFloat, hero: Bool = false) -> some View {
        let key = TileFrames.Key(assetID: asset.id, hero: hero)
        return AssetTile(asset: asset, size: size, radius: ZoomLevel.months.tileRadius,
                  selected: selection.isSelecting ? selection.contains(asset.id) : nil,
                  imageSize: hero ? .preview : .thumbnail)
            .onTapGesture { activate(asset) }
            .onLongPressGesture { select(asset) }
            .accessibilityAction { activate(asset) }
            .accessibilityAction(named: "Select") { select(asset) }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(viewport)) } action: {
                tileFrames.frames[key] = $0
            }
            .onDisappear { tileFrames.frames[key] = nil }
    }

    private func activate(_ asset: Asset) {
        if selection.isSelecting { selection.toggle(asset.id) } else { open(asset) }
    }

    private func select(_ asset: Asset) {
        guard !selection.isSelecting else { return }
        selection.isSelecting = true
        selection.toggle(asset.id)
    }
}

/// Geometry is read by the paint gesture without invalidating the grid as it scrolls.
private final class TileFrames {
    struct Key: Hashable {
        let assetID: String
        let hero: Bool
    }

    var frames: [Key: CGRect] = [:]

    func asset(at point: CGPoint) -> String? {
        frames.first { $0.value.contains(point) }?.key.assetID
    }
}
