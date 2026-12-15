import SwiftUI

/// iPhone bottom bar: a dark glass capsule of section icons next to a matching round search button.
///
/// While the All photos grid scrolls (and for a moment after) the capsule shows the zoom levels
/// instead, so a level is one tap away mid-scroll.
struct DialBar: View {
    let sections: [AppSection]
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(ZoomLevel.storageKey) private var levelRaw = ZoomLevel.months.rawValue
    @State private var phase = ZoomDialPhase()
    @GestureState private var touching = false

    /// Levels only make sense for the grid on screen.
    private var showsLevels: Bool { phase.showsLevels && router.section == .allPhotos }

    /// Home reaches the other sections through its own links (All photos, spells), so there the
    /// bar is only the search button, on the trailing side.
    private var searchOnly: Bool { router.section == .home }

    var body: some View {
        HStack(spacing: 10) {
            if searchOnly {
                Spacer(minLength: 0)
            } else {
                dial.transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .trailing)))
            }
            SearchOrb { router.openSearch() }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : Motion.snappy, value: searchOnly)
    }

    private var dial: some View {
        ZStack {
            if showsLevels {
                DialStrip(items: ZoomLevel.allCases, current: ZoomLevel(rawValue: levelRaw) ?? .months,
                          title: \.title, icon: nil, label: "Zoom", select: selectLevel)
                    .transition(.opacity)
            } else {
                DialStrip(items: sections, current: router.section, title: \.dialName, icon: \.barIcon,
                          label: "Sections", select: selectSection)
                    .transition(.opacity)
            }
        }
        .padding(5)
        .frame(height: DialStyle.height)
        .barGlass(Capsule())
        .contentShape(Capsule())
        // Touching the bar keeps the levels up; @GestureState also resets if the touch is canceled.
        .simultaneousGesture(DragGesture(minimumDistance: 0).updating($touching) { _, state, _ in state = true })
        .onChange(of: touching) { _, on in phase.touch(on) }
        .onChange(of: router.libraryScrolling, initial: true) { _, on in phase.scroll(on) }
        .task(id: phase.waitingToReturn ? phase.generation : -1) {
            guard phase.waitingToReturn else { return }
            try? await Task.sleep(for: ZoomDialPhase.lingerDelay)
            guard !Task.isCancelled else { return }
            phase.lingerExpired()
        }
        .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.25), value: showsLevels)
    }

    private func selectSection(_ s: AppSection) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : Motion.snappy) { router.go(s) }
        Haptics.tick()
    }

    /// The grid anchors on its topmost visible photo when the level changes, as it does for the in-header picker.
    private func selectLevel(_ l: ZoomLevel) {
        guard l.rawValue != levelRaw else { return }
        withAnimation(Motion.snappy) { levelRaw = l.rawValue }
        Haptics.tick()
    }
}

/// Items in equal-width slots. A soft glass lens sits behind the current one and slides to the
/// new one when it changes (it crossfades under Reduce Motion). Items are icons (sections) or
/// short words (zoom levels). Tap an item or swipe to change it. One adjustable VoiceOver element.
private struct DialStrip<Item: Identifiable & Hashable>: View {
    let items: [Item]
    let current: Item
    let title: (Item) -> String
    /// SF Symbol base name per item; nil shows the title instead.
    let icon: ((Item) -> String)?
    /// VoiceOver label for the whole strip ("Sections", "Zoom").
    let label: String
    let select: (Item) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let swipeThreshold: CGFloat = 28

    private var currentIndex: Int { items.firstIndex(of: current) ?? 0 }

    var body: some View {
        GeometryReader { geo in
            let slot = geo.size.width / CGFloat(max(1, items.count))
            ZStack(alignment: .leading) {
                lens
                    .frame(width: slot, height: geo.size.height)
                    .offset(x: slot * CGFloat(currentIndex))
                    .animation(reduceMotion ? .easeInOut(duration: 0.2) : Motion.snappy, value: currentIndex)
                    .allowsHitTesting(false)
                HStack(spacing: 0) { ForEach(items) { cell($0) } }
            }
        }
        .simultaneousGesture(swipe)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(title(current))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: move(by: 1)
            case .decrement: move(by: -1)
            @unknown default: break
            }
        }
    }

    /// With Reduce Motion the lens is a new view at each position, so it fades instead of sliding.
    @ViewBuilder private var lens: some View {
        let shape = Capsule().fill(.white.opacity(DialStyle.lensOpacity))
        if reduceMotion {
            shape.id(currentIndex).transition(.opacity)
        } else {
            shape
        }
    }

    private func cell(_ item: Item) -> some View {
        let isCurrent = item == current
        return Button { select(item) } label: {
            Group {
                if let icon {
                    Image(systemName: icon(item))
                        .symbolVariant(isCurrent ? .fill : .none)
                        .font(.system(size: 19, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                } else {
                    Text(title(item))
                        .font(.system(size: 14, weight: isCurrent ? .bold : .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .foregroundStyle(.white.opacity(isCurrent ? 1 : DialStyle.dimmedOpacity))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 16)
            .onEnded { v in
                guard abs(v.translation.width) > swipeThreshold, abs(v.translation.width) > abs(v.translation.height) else { return }
                move(by: v.translation.width < 0 ? 1 : -1)
            }
    }

    private func move(by offset: Int) {
        guard let next = DialSections.neighbor(of: current, offset: offset, in: items) else { return }
        select(next)
    }
}

/// Bar colors and size. The dark tint keeps icons readable over a busy photo grid: with the tint
/// at 55%, dimmed items at 72% white reach at least 4.5:1 over backdrops up to about 75% gray.
private enum DialStyle {
    static let height: CGFloat = 56
    static let tintOpacity = 0.55
    static let dimmedOpacity = 0.72
    static let strokeOpacity = 0.18
    static let lensOpacity = 0.16
}

private extension View {
    /// The bar's surface: dark tint under system glass, hairline stroke.
    func barGlass<S: InsettableShape>(_ shape: S) -> some View {
        background(Color.black.opacity(DialStyle.tintOpacity), in: shape)
            .liquidGlass(in: shape, interactive: false)
            .overlay(shape.strokeBorder(.white.opacity(DialStyle.strokeOpacity), lineWidth: 1))
    }
}

private extension AppSection {
    /// VoiceOver value: All photos reads as "Library".
    var dialName: String { self == .allPhotos ? "Library" : title }
    /// Outline symbol; the current section shows its filled variant.
    var barIcon: String {
        switch self {
        case .allPhotos: "photo.on.rectangle"
        case .home: "house"
        case .people: "person.2"
        case .places: "map"
        default: icon
        }
    }
}

/// Round search button in the same dark glass as the bar.
struct SearchOrb: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: DialStyle.height, height: DialStyle.height)
                .barGlass(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Search")
        .accessibilityHint("Search your library by meaning, people, places and dates")
    }
}
