import SwiftUI

/// What a grid row needs from `TimelineGrid`. The closures are left out of `TimelineRowView`'s
/// equality, so the grid can build a fresh set on every update without invalidating its rows.
struct GridRowActions {
    var tap: (Asset) -> Void
    var longPress: (Asset) -> Void
    var hover: (Asset) -> Void
    var sectionAssetIDs: (String) -> [String]?
    var frameChanged: (GridRow, CGRect) -> Void
    var rowGone: (GridRow) -> Void
    var tilesAppeared: (GridRow) -> Void
    var placeholderAppeared: (GridRow) -> Void
    /// A month or year word was tapped.
    var openJumpList: () -> Void
}

/// One flattened grid row (header, tiles or placeholder).
///
/// Equatable on purpose: the grid re-evaluates for scrolling state, the current month and zoom,
/// and without this every visible row (up to ~30 rows of 14 tiles) would re-run its body each time.
struct TimelineRowView: View, Equatable {
    let row: GridRow
    let tile: CGFloat
    let spacing: CGFloat
    let level: ZoomLevel
    let selection: SelectionModel
    let hoverEnabled: Bool
    /// The All photos mosaic: huge month and year words, hero blocks.
    var mosaic = false
    var heroes = HeroClock()
    let actions: GridRowActions

    static func == (a: Self, b: Self) -> Bool {
        a.tile == b.tile && a.spacing == b.spacing && a.level == b.level && a.row == b.row
            && a.selection === b.selection && a.hoverEnabled == b.hoverEnabled && a.mosaic == b.mosaic && a.heroes === b.heroes
    }

    /// The tile under a tap at `x` within the row, ignoring the gaps between tiles.
    private func asset(atX x: CGFloat, in assets: [Asset]) -> Asset? {
        let pitch = tile + spacing
        guard x >= 0, pitch > 0 else { return nil }
        let col = Int(x / pitch)
        guard x - CGFloat(col) * pitch <= tile else { return nil }
        return assets[safe: col]
    }

    var body: some View {
        switch row.kind {
        case .yearHeader(let year, let count) where mosaic:
            MosaicWordHeader(word: String(year), size: 112, direction: year % 2 == 0 ? 1 : -1,
                             line: Text("\(count.formatted()) \(count == 1 ? "photo" : "photos")"),
                             accessibilityTitle: "\(String(year)), \(count.formatted()) \(count == 1 ? "photo" : "photos")",
                             onTap: actions.openJumpList) {
                selectAllButton(row.section)
            }
        case .mosaicHeader(let date, let count, let first):
            let year = String(LocalClock.year(date))
            let noun = count == 1 ? "photo" : "photos"
            MosaicWordHeader(word: LocalClock.string(date, .monthLong).lowercased(), size: first ? 112 : 88,
                             direction: LocalClock.monthKey(date) % 2 == 0 ? 1 : -1,
                             line: Text("\(Text(verbatim: year).fontWeight(.bold).foregroundStyle(.white)) · \(count.formatted()) \(noun)"),
                             accessibilityTitle: "\(LocalClock.string(date, .monthLongYear)), \(count.formatted()) \(noun)",
                             onTap: actions.openJumpList) {
                if selection.isSelecting {
                    selectAllButton(row.section)
                } else if first {
                    Text("tap the month to jump").font(.system(size: 12, weight: .medium)).foregroundStyle(Tokens.textTertiary)
                        .accessibilityHidden(true)
                }
            }
        case .heroBlock(let picks, let tiles, let leading, let columns, let count):
            heroBlock(picks: picks, tiles: tiles, leading: leading, columns: columns, count: count)
        case .yearHeader(let year, let count):
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: String(year)).titleStyle(40).tabular()
                Spacer()
                Text("\(count.formatted()) items").font(.label).foregroundStyle(Tokens.textSecondary)
                selectAllButton(row.section)
            }
            .padding(.top, 22).padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
        case .monthHeader(let date, let count):
            HStack(alignment: .firstTextBaseline) {
                Text(LocalClock.string(date, .monthLong)).font(.title2.weight(.heavy)).tracking(-0.6).foregroundStyle(.white)
                Text(verbatim: String(LocalClock.year(date))).font(.title3.weight(.semibold)).foregroundStyle(Tokens.textSecondary).tabular()
                Spacer()
                Text("\(count.formatted())").font(.label).foregroundStyle(Tokens.textTertiary).tabular()
                selectAllButton(row.section)
            }
            .padding(.top, 18).padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
        case .dayHeader(let date, let places, let count):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(LocalClock.string(date, .weekdayDayMonth)).font(.headline.weight(.bold)).foregroundStyle(.white)
                if !places.isEmpty {
                    Text(places.joined(separator: " · ")).font(.subheadline).foregroundStyle(Tokens.textSecondary).lineLimit(1)
                }
                Spacer()
                Text("\(count)").font(.label).foregroundStyle(Tokens.textTertiary).tabular()
                selectAllButton(row.section)
            }
            .padding(.top, 16).padding(.bottom, 2)
            .accessibilityAddTraits(.isHeader)
        case .tiles(let assets):
            HStack(spacing: spacing) {
                ForEach(assets) { a in tileButton(a) }
            }
            .frame(height: tile, alignment: .leading)
            // One tap handler per row instead of one per tile: a Years row has 14 tiles, and per-tile
            // gestures were the largest cost of building rows while scrolling.
            .gesture(SpatialTapGesture().onEnded { tap in
                if let a = asset(atX: tap.location.x, in: assets) { actions.tap(a) }
            })
            .modifier(RowHover(on: hoverEnabled, assets: assets, tile: tile, spacing: spacing, actions: actions))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("gridViewport")) } action: { f in
                actions.frameChanged(row, f)
            }
            .onAppear { actions.tilesAppeared(row) }
            .onDisappear { actions.rowGone(row) }
        case .placeholder(let n):
            HStack(spacing: spacing) {
                ForEach(0..<n, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: level.tileRadius, style: .continuous)
                        .fill(Color.white.opacity(0.05))
                        .frame(width: tile, height: tile)
                }
            }
            .frame(height: tile, alignment: .leading)
            .onAppear { actions.placeholderAppeared(row) }
            .accessibilityHidden(true)
        }
    }

    /// A 2×2 live tile with the other tiles in two rows beside it.
    private func heroBlock(picks: [Asset], tiles: [Asset], leading: Bool, columns: Int, count: Int) -> some View {
        let heroSize = tile * 2 + spacing
        let besideCols = max(1, columns - 2)
        let besideWidth = HeroBlockGeometry.besideWidth(columns: columns, tile: tile, spacing: spacing)
        let hero = MosaicHeroTile(bucketID: row.bucket.id, title: LocalClock.string(row.bucket.date, .monthLongYear), picks: picks,
                                  count: count, size: heroSize, clock: heroes, selection: selection, actions: actions)
        let beside = VStack(alignment: .leading, spacing: spacing) {
            ForEach(0..<2, id: \.self) { r in
                let chunk = Array(tiles.dropFirst(r * besideCols).prefix(besideCols))
                HStack(spacing: spacing) {
                    ForEach(chunk) { a in tileButton(a) }
                }
                .frame(width: besideWidth, height: tile, alignment: .leading)
                .gesture(SpatialTapGesture().onEnded { tap in
                    if let a = asset(atX: tap.location.x, in: chunk) { actions.tap(a) }
                })
                .modifier(RowHover(on: hoverEnabled, assets: chunk, tile: tile, spacing: spacing, actions: actions))
            }
        }
        .frame(width: besideWidth, height: heroSize, alignment: .topLeading)
        return HStack(spacing: spacing) {
            if leading { hero; beside } else { beside; hero }
        }
        .frame(height: heroSize, alignment: .leading)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("gridViewport")) } action: { f in
            actions.frameChanged(row, f)
        }
        .onAppear { actions.tilesAppeared(row) }
        .onDisappear { actions.rowGone(row) }
    }

    @ViewBuilder private func selectAllButton(_ section: String) -> some View {
        if selection.isSelecting, let ids = actions.sectionAssetIDs(section), !ids.isEmpty {
            let all = Set(ids).isSubset(of: Set(ids.filter { selection.contains($0) }))
            Button(all ? "Deselect" : "Select all") { selection.selectAll(ids) }
                .font(.label)
                .padding(.horizontal, 10).frame(minHeight: 32)
                .glassCapsule(fill: 0.14)
                .foregroundStyle(.white)
                .frame(minHeight: 44)
        }
    }

    private func tileButton(_ a: Asset) -> some View {
        AssetTile(asset: a, size: tile, radius: level.tileRadius, showBadges: level != .years,
                  selected: selection.isSelecting ? selection.contains(a.id) : nil, maxPixel: level.thumbnailMaxPixel,
                  hoverEnabled: hoverEnabled)
            .accessibilityAction { actions.tap(a) }
            .onLongPressGesture(minimumDuration: 0.35) { actions.longPress(a) }
    }
}

/// Tracks the hovered tile for the whole row with one continuous-hover handler.
struct RowHover: ViewModifier {
    let on: Bool; let assets: [Asset]; let tile: CGFloat; let spacing: CGFloat; let actions: GridRowActions
    func body(content: Content) -> some View {
        if on {
            content.onContinuousHover { phase in
                guard case .active(let p) = phase, tile + spacing > 0 else { return }
                let pitch = tile + spacing
                let col = Int(max(0, p.x) / pitch)
                if p.x - CGFloat(col) * pitch <= tile, let a = assets[safe: col] { actions.hover(a) }
            }
        } else { content }
    }
}
