import SwiftUI

/// "More like this": a photo in the middle, the ones closest to it around it, and more further out. A tap opens
/// one in the Viewer, whose own More like this moves it to the middle here. It works in Search's stack and in each section's.
struct SimilarPhotosView: View {
    let page: SimilarPhotos

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.stackSection) private var stackSection
    @Environment(\.inSearchStack) private var inSearchStack
    @Environment(\.zoomNamespace) private var zoomNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var widthClass

    private var layout: SimilarLayout { session.search.amount == .pad ? .pad : .phone }
    private var hovers: Bool { layout == .pad && !reduceMotion }

    private struct Item: Identifiable {
        enum Ring { case middle, near, far }
        let id: String
        let asset: Asset
        let rect: CGRect
        let ring: Ring
        /// Its turn: the middle is 0, then the closest first.
        let order: Int
    }

    private var removed: Set<String> { session.actions.removedIDs }
    private var results: [Asset]? { page.results(without: removed) }
    private var isGone: Bool { removed.contains(page.current.photo.id) }

    /// `PhotoSwipeBack` has the edge swipe on a page that was opened from a photo.
    private var leadsToPhoto: Bool {
        let section = stackSection ?? router.section
        return !inSearchStack && router.leadsToPhoto(from: router.paths[section] ?? [], in: section)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if page.showsAll, let results, !results.isEmpty {
                grid(results)
            } else {
                around
            }
        }
        .safeAreaInset(edge: .bottom) { footer }
        .background { AmbientBackground() }
        .background {
            if page.canStepBack && !leadsToPhoto { TileSwipeBack { stepBack() }.accessibilityHidden(true) }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: page.current.photo.id, initial: true) {
            session.ambient.focus(thumbhash: page.current.photo.thumbhash, key: "similar-\(page.current.photo.id)")
        }
        .onChange(of: removed, initial: true) { page.forget(removed) }
        .onChange(of: results?.count) { _, count in
            guard let count else { return }
            AccessibilityNotification.Announcement(
                count == 0 ? page.current.chip.nothing : "\(count) photos like this"
            ).post()
        }
        .task { page.load() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("like this").titleStyle(50, lines: 1)
            Text(page.showsAll ? "The closest first" : "Closest in the middle, then further out")
                .font(.subheadline.weight(.medium)).foregroundStyle(Tokens.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    // MARK: Around the middle

    private var around: some View {
        GeometryReader { g in
            let results = results
            let shown = Array((results ?? []).prefix(layout.limit))
            // While the server is asked, faint places stand where the photos will come.
            let isWaiting = results == nil && page.failure == nil && !isGone
            let places = layout.place(
                count: isWaiting ? layout.limit : shown.count,
                in: CGSize(width: max(0, g.size.width - 30), height: g.size.height))
            let items = isGone ? [] : self.items(shown, places)
            ZStack(alignment: .topLeading) {
                if isWaiting { placeholders(places) }
                ForEach(items) { item in
                    tile(item)
                        .frame(width: item.rect.width, height: item.rect.height)
                        .position(x: item.rect.midX, y: item.rect.midY)
                        .zIndex(item.ring == .middle ? 1 : 0)
                        .transition(.opacity)
                }
                message(results, below: places.middle, width: g.size.width - 30)
            }
            .frame(width: max(0, g.size.width - 30), height: g.size.height, alignment: .topLeading)
            .frame(maxWidth: .infinity)
            .animation(animation, value: items.map(\.id))
            // The drift rests while the photo page covers this one.
            .motionRests(router.viewer != nil || router.searchViewer != nil)
            .accessibilityElement(children: .contain)
        }
    }

    private func items(_ shown: [Asset], _ places: SimilarLayout.Places) -> [Item] {
        // A photo that stays on the page travels to its new place. Under Reduce Motion every new page is new, and fades.
        let pageID = reduceMotion ? "\(page.steps.count) \(page.current.chip.title) " : ""
        func item(_ asset: Asset, _ rect: CGRect, _ ring: Item.Ring, _ order: Int) -> Item {
            Item(id: pageID + asset.id, asset: asset, rect: rect, ring: ring, order: order)
        }
        let rects = places.near + places.far
        return [item(page.current.photo, places.middle, .middle, 0)]
            + zip(shown, rects).enumerated().map { i, pair in
                item(pair.0, pair.1, i < places.near.count ? .near : .far, i + 1)
            }
    }

    private func tile(_ item: Item) -> some View {
        let isMiddle = item.ring == .middle
        // The outer rows nearly touch in the smallest iPad windows.
        let drift = layout == .pad ? min(4, max(0, (item.rect.width - Tokens.tapTarget) / 2)) : 4
        let shape = RoundedRectangle(cornerRadius: item.rect.width * 0.25, style: .continuous)
        return Button {
            open(at: item.order)
        } label: {
            AssetImage(id: item.asset.id, thumbhash: item.asset.thumbhash, size: isMiddle ? .preview : .thumbnail)
                .clipShape(shape)
                .overlay(shape.strokeBorder(.white.opacity(isMiddle ? 1 : 0.3), lineWidth: isMiddle ? 3 : 1))
                .contentShape(shape)
                .zoomSource(item.asset.id, zoomNS)
                .shadow(color: isMiddle ? session.ambient.accent.opacity(0.65) : .clear, radius: 30)
        }
        .buttonStyle(.plain)
        .modifier(PointerLift(on: hovers))
        .bob(
            amplitude: isMiddle ? 0 : drift, period: 3.5 + Double(item.order % 4) * 0.5,
            phase: Double(item.order) * 0.13
        )
        .opacity(item.ring == .far ? 0.5 : 1)
        .accessibilityLabel(
            isMiddle ? "In the middle, \(item.asset.accessibilityLabel)" : item.asset.accessibilityLabel
        )
        .accessibilityHint("Opens the photo")
        .accessibilitySortPriority(Double(-item.order))
    }

    private func placeholders(_ places: SimilarLayout.Places) -> some View {
        ForEach(Array((places.near + places.far).enumerated()), id: \.offset) { i, rect in
            RoundedRectangle(cornerRadius: rect.width * 0.25, style: .continuous)
                .fill(.white.opacity(i < places.near.count ? 0.08 : 0.04))
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
                .transition(.opacity)
                .accessibilityHidden(true)
        }
    }

    /// Why there is nothing around the middle photo, under it.
    @ViewBuilder private func message(_ results: [Asset]?, below middle: CGRect, width: CGFloat) -> some View {
        let text: String? =
            if isGone {
                "This photo was deleted."
            } else {
                switch page.failure {
                case .unseen: "Immich hasn't looked at this photo yet."
                case .other(let message): message
                case nil: results?.isEmpty == true ? page.current.chip.nothing : nil
                }
            }
        if let text {
            VStack(spacing: 12) {
                Text(text)
                    .font(.callout.weight(.medium)).foregroundStyle(Tokens.textSecondary)
                    .multilineTextAlignment(.center)
                if case .other = page.failure, !isGone {
                    Button("Retry") { page.retry() }.buttonStyle(GlassPillStyle()).frame(minHeight: Tokens.tapTarget)
                }
            }
            .frame(width: max(0, width - 40))
            // Under the middle photo, and under the one that stands alone below it.
            .offset(x: 20, y: (isGone ? middle.minY : middle.maxY) + 28)
            .transition(.opacity)
        }
    }

    // MARK: All

    private func grid(_ photos: [Asset]) -> some View {
        GeometryReader { g in
            let spacing = SearchPhotoGrid.spacing
            let grid = SearchPhotoGrid(width: max(0, g.size.width - 32), regular: widthClass == .regular)
            ScrollView {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.fixed(grid.side), spacing: spacing), count: grid.columns),
                    spacing: spacing
                ) {
                    ForEach(Array(photos.enumerated()), id: \.element.id) { i, photo in
                        AssetTile(asset: photo, size: grid.side, radius: 16, hoverEnabled: hovers)
                            .onTapGesture { router.openViewer(photos, at: i) }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
            }
        }
        .transition(.opacity)
    }

    // MARK: Chips and back

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Nothing narrows what the server can't look for at all.
            if page.failure != .unseen && !isGone {
                ViewThatFits(in: .horizontal) {
                    chipRow
                    ScrollView(.horizontal, showsIndicators: false) { chipRow }
                }
                .frame(maxWidth: .infinity)
            }
            back.padding(.leading, ViewerRoom.sideMargin)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, ViewerRoom.barBottom)
    }

    private var chipRow: some View {
        HStack(spacing: 8) {
            ForEach(page.chips, id: \.self) { chip in
                chipButton(chip.title, isSelected: chip == page.current.chip) { choose(chip) }
            }
            if results?.isEmpty == false {
                chipButton("All", isSelected: page.showsAll) { toggleAll() }
            }
        }
        .padding(.horizontal, 16)
    }

    private func chipButton(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tick()
            action()
        } label: {
            Text(title)
                .font(.subheadline.weight(.bold)).lineLimit(1)
                .foregroundStyle(isSelected ? .black : .white)
                .padding(.horizontal, 15).frame(minHeight: Tokens.tapTarget)
                .background(Capsule().fill(isSelected ? .white : Color(hex: 0x14161E, opacity: 0.62)))
                .overlay(Capsule().strokeBorder(.white.opacity(0.24), lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder private var back: some View {
        if page.canStepBack {
            BackOrb(
                target: BackTarget(icon: "chevron.backward", title: "the photos around"), action: stepBack)
        } else {
            BackOrb()
        }
    }

    // MARK: Actions

    private var animation: Animation { reduceMotion ? Motion.fade : Motion.spring }

    private func choose(_ chip: SimilarChip) {
        withAnimation(animation) { page.choose(chip) }
    }

    private func toggleAll() {
        withAnimation(Motion.fade) { page.showsAll.toggle() }
    }

    private func stepBack() {
        withAnimation(animation) { _ = page.stepBack() }
    }

    /// The Viewer, on the middle photo (0) or one of those like it, the closest first.
    private func open(at index: Int) {
        router.openViewer([page.current.photo] + (results ?? []), at: index)
    }
}
