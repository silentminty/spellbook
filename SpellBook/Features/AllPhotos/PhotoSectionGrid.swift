import SwiftUI
import UIKit

/// A page that fills the screen above the sections, with its own bottom bar until it is scrolled away. By heart's wall.
struct PhotoSectionGridCover {
    /// The middle button that scrolls to the sections: its label, and shorter ones for when room is tight. Empty for none.
    let openLabels: [String]
    let openHint: String
    /// The middle button that scrolls back up.
    let closeLabel: String
    let back: (() -> Void)?
    /// All photos on what the cover shows; nil leaves the button out.
    let openAllPhotos: (() -> Void)?
    /// While a finger drags the cover sideways.
    let isScrollLocked: Bool
    /// Whether the cover is scrolled away.
    let isPast: Binding<Bool>
}

/// Scroll and selection controls for photo pages grouped into sections.
struct PhotoSectionGrid<Section, Heading: View, SectionContent: View>: View {
    let sections: [Section]
    let sectionID: KeyPath<Section, Int>
    let jumpRows: [PhotoSectionJumpRow]
    let jumpSubtitle: String
    let jumpHint: String
    let initialSection: Int?
    let selection: SelectionModel
    let openTimeline: (Int) -> Void
    var showsBottomBar = true
    var cover: PhotoSectionGridCover? = nil
    @ViewBuilder let heading: () -> Heading
    @ViewBuilder let sectionContent: (Section, PhotoSectionGridLayout) -> SectionContent

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scroll = ScrollPosition(idType: Int.self, edge: .top)
    @State private var didHandleInitialScroll = false
    @State private var showsJump = false
    @State private var tileFrames = TileFrames()
    @GestureState private var painting = false
    @State private var paintAxis: Axis?
    @Namespace private var viewport

    private let gap = ZoomLevel.months.spacing
    private var bottomInset: CGFloat { showsBottomBar ? 76 : 12 }

    var body: some View {
        ZStack {
            grid
                .accessibilityHidden(showsJump)
                .allowsHitTesting(!showsJump)
                .safeAreaInset(edge: .top, spacing: showsBottomBar || !selection.isSelecting ? 0 : 4) {
                    if !showsBottomBar && selection.isSelecting { selectionActions }
                }
            // Above the grid, not overlays on it: after a jump, taps on a grid overlay land on the photo behind it.
            if showsBottomBar && !showsJump { controls.transition(.opacity) }
            if showsJump {
                PhotoSectionJumpList(
                    rows: jumpRows, subtitle: jumpSubtitle, current: currentSection,
                    onJump: jump, onClose: closeJumpList
                )
                .transition(reduceMotion ? .opacity : .scale(scale: 0.96).combined(with: .opacity))
                .zIndex(1)
            }
        }
        .animation(reduceMotion ? Motion.fade : Motion.spring, value: selection.isSelecting)
        .onKeyPress(.escape) {
            guard showsBottomBar else { return .ignored }
            if showsJump { closeJumpList(); return .handled }
            guard selection.isSelecting else { return .ignored }
            selection.done()
            return .handled
        }
    }

    private var controls: some View {
        VStack(spacing: 0) {
            if selection.isSelecting {
                selectionActions.transition(.opacity)
            }
            Spacer(minLength: 0)
            if let cover { coverBar(cover) } else { bottomBar }
        }
    }

    private var selectionActions: some View {
        SelectionActions(selection: selection)
            .padding(.top, 4).padding(.trailing, 20)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var grid: some View {
        GeometryReader { geo in
            let isPad = UIDevice.current.userInterfaceIdiom == .pad
            let columns = ZoomLevel.days.columns(regular: isPad)
            let padding: CGFloat = isPad && geo.size.width >= 360 ? 20 : 10
            let tile = max(
                Tokens.tapTarget, floor((geo.size.width - padding * 2 - gap * CGFloat(columns - 1)) / CGFloat(columns)))
            let layout = PhotoSectionGridLayout(
                columns: columns, tile: tile, tileFrames: tileFrames, viewport: viewport)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    heading()
                        .padding(.horizontal, cover == nil ? padding : 0)
                        .onScrollVisibilityChange(threshold: 0.01) { isVisible in
                            // Once the heading is laid out, the initial section can be scrolled into view.
                            guard isVisible, !didHandleInitialScroll else { return }
                            didHandleInitialScroll = true
                            if let initialSection {
                                withAnimation(nil) { scroll.scrollTo(id: initialSection, anchor: .top) }
                            }
                        }
                    ForEach(sections, id: sectionID) { section in
                        let id = section[keyPath: sectionID]
                        let isLastSection = id == jumpRows.last?.id
                        sectionContent(section, layout)
                            // Even a short last section can align its header with the top of the viewport.
                            .frame(
                                minHeight: isLastSection ? max(0, geo.size.height - bottomInset) : nil,
                                alignment: .topLeading
                            )
                            // Inside the scroll target: around it, the grid opens scrolled sideways by the padding.
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, padding)
                            .id(id)
                    }
                }
                .scrollTargetLayout()
                .padding(.bottom, bottomInset)
            }
            .scrollPosition($scroll, anchor: .top)
            .scrollIndicators(.hidden)
            .scrollDisabled(cover?.isScrollLocked ?? false)
            .onScrollGeometryChange(for: Bool.self) {
                $0.contentOffset.y + $0.contentInsets.top > $0.containerSize.height * 0.4
            } action: { _, isPast in
                cover?.isPast.wrappedValue = isPast
            }
            .overlay(alignment: .bottom) {
                if cover != nil {
                    // The bar stays readable over the photos behind it.
                    LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 100)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
            }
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

    private var currentSection: Int? {
        let visible = scroll.viewID(type: Int.self)
        return jumpRows.first { $0.id == visible }?.id ?? jumpRows.first?.id
    }

    private var bottomBar: some View {
        HStack(spacing: 10) {
            BackOrb()
            Spacer(minLength: 0)
            if !jumpRows.isEmpty {
                JumpOrb(hint: jumpHint) {
                    Haptics.tick()
                    withAnimation(reduceMotion ? Motion.fade : Motion.spring) { showsJump = true }
                }
                Spacer(minLength: 0)
                TimelineOrb {
                    guard let currentSection else { return }
                    Haptics.tick()
                    withAnimation(reduceMotion ? Motion.fade : Motion.snappy) { openTimeline(currentSection) }
                }
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
    }

    @ViewBuilder private func coverBar(_ cover: PhotoSectionGridCover) -> some View {
        let isPast = cover.isPast.wrappedValue
        HStack(spacing: 10) {
            BackOrb(action: cover.back)
            Spacer(minLength: 0)
            if !jumpRows.isEmpty, !cover.openLabels.isEmpty {
                coverButton(isPast ? [cover.closeLabel] : cover.openLabels, pointsUp: !isPast) {
                    Haptics.tick()
                    withAnimation(reduceMotion ? nil : Motion.spring) {
                        if isPast {
                            scroll.scrollTo(edge: .top)
                        } else {
                            scroll.scrollTo(id: jumpRows[0].id, anchor: .top)
                        }
                    }
                }
                .accessibilityHint(isPast ? "" : cover.openHint)
                if isPast {
                    JumpOrb(hint: jumpHint) {
                        Haptics.tick()
                        withAnimation(reduceMotion ? Motion.fade : Motion.spring) { showsJump = true }
                    }
                }
                Spacer(minLength: 0)
            }
            if isPast {
                TimelineOrb {
                    guard let currentSection else { return }
                    Haptics.tick()
                    withAnimation(reduceMotion ? Motion.fade : Motion.snappy) { openTimeline(currentSection) }
                }
            } else if let openAllPhotos = cover.openAllPhotos {
                TimelineOrb(action: openAllPhotos)
            } else {
                // Keeps the middle button centered.
                Color.clear.frame(width: DialStyle.height, height: DialStyle.height)
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
    }

    /// The white capsule between the orbs. Where room is tight it takes a shorter label and then shrinks, so it never
    /// pushes an orb off the page.
    private func coverButton(_ labels: [String], pointsUp: Bool, action: @escaping () -> Void) -> some View {
        func label(_ text: String) -> some View {
            HStack(spacing: 7) {
                Image(systemName: pointsUp ? "chevron.up" : "chevron.down").font(.footnote.weight(.bold))
                Text(text).font(.subheadline.weight(.semibold)).lineLimit(1)
            }
            .foregroundStyle(.black)
        }
        return Button(action: action) {
            ViewThatFits(in: .horizontal) {
                ForEach(labels, id: \.self) { label($0) }
                label(labels.last ?? "").minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 18)
            .frame(minWidth: Tokens.tapTarget, minHeight: Tokens.tapTarget)
            .background(.white, in: Capsule())
            .contentShape(Capsule())
            // A bar button: it grows with the text size up to a point, so a big number still fits between the orbs.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        .buttonStyle(.plain)
        .layoutPriority(1)
        .accessibilityLabel(labels.first ?? "")
    }

    private func jump(to id: Int) {
        Haptics.tap()
        withAnimation(reduceMotion ? nil : Motion.snappy) { scroll.scrollTo(id: id, anchor: .top) }
        closeJumpList()
    }

    private func closeJumpList() {
        withAnimation(reduceMotion ? Motion.fade : Motion.snappy) { showsJump = false }
    }

    private var paintGesture: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named(viewport))
            .updating($painting) { _, active, _ in active = true }
            .onChanged { drag in
                if paintAxis == nil {
                    let t = CGPoint(x: drag.translation.width, y: drag.translation.height)
                    guard LibraryDragSelect.startsPainting(translation: t),
                        let id = tileFrames.asset(at: drag.startLocation)
                    else {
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

struct PhotoSectionGridLayout {
    let columns: Int
    let tile: CGFloat
    fileprivate let tileFrames: TileFrames
    fileprivate let viewport: Namespace.ID
}

struct PhotoSectionHeader: View {
    let title: String
    let subtitle: String
    let accessibilityTitle: String
    let assets: [Asset]
    let selection: SelectionModel

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: title).titleStyle(MosaicGeometry.wordSize(first: false), casing: nil)
                Text(subtitle).font(.subheadline.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityTitle)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if selection.isSelecting {
                let allSelected = assets.allSatisfy { selection.contains($0.id) }
                Button(allSelected ? "Deselect" : "Select all") { selection.selectAll(assets.map(\.id)) }
                    .buttonStyle(GlassPillStyle())
                    .accessibilityHint("Photos from \(title)")
            }
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 5)
    }
}

struct PhotoSectionMosaic: View {
    let photos: PhotoMosaic
    let layout: PhotoSectionGridLayout
    let selection: SelectionModel
    let open: (Asset) -> Void
    var onCoverVisibilityChange: (Bool) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let gap = ZoomLevel.months.spacing

    var body: some View {
        let rows = photos.split(columns: layout.columns)
        VStack(alignment: .leading, spacing: gap) {
            HStack(alignment: .top, spacing: gap) {
                ZStack {
                    photo(photos.cover, size: layout.tile * 2 + gap, hero: true)
                        .id(photos.cover.id)
                        .transition(.opacity)
                }
                .animation(reduceMotion ? nil : Motion.fade, value: photos.cover.id)
                .onScrollVisibilityChange(threshold: 0.01) { onCoverVisibilityChange($0) }
                tileRows(rows.beside, columns: layout.columns - 2)
            }
            tileRows(rows.below, columns: layout.columns)
        }
    }

    private func tileRows(_ assets: ArraySlice<Asset>, columns: Int) -> some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.fixed(layout.tile), spacing: gap), count: columns),
            alignment: .leading, spacing: gap
        ) {
            ForEach(assets) { photo($0, size: layout.tile) }
        }
    }

    private func photo(_ asset: Asset, size: CGFloat, hero: Bool = false) -> some View {
        let key = TileFrames.Key(assetID: asset.id, hero: hero)
        return AssetTile(
            asset: asset, size: size, radius: ZoomLevel.months.tileRadius,
            selected: selection.isSelecting ? selection.contains(asset.id) : nil,
            imageSize: hero ? .preview : .thumbnail
        )
        .onTapGesture { activate(asset) }
        .onLongPressGesture { select(asset) }
        .accessibilityAction { activate(asset) }
        .accessibilityAction(named: "Select") { select(asset) }
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .named(layout.viewport))
        } action: {
            layout.tileFrames.frames[key] = $0
        }
        .onDisappear { layout.tileFrames.frames[key] = nil }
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
fileprivate final class TileFrames {
    struct Key: Hashable {
        let assetID: String
        let hero: Bool
    }

    var frames: [Key: CGRect] = [:]

    func asset(at point: CGPoint) -> String? {
        frames.first { $0.value.contains(point) }?.key.assetID
    }
}
