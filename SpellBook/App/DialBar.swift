import SwiftUI

/// iPhone bottom bar: a dark glass capsule of section icons next to a matching round search button.
struct DialBar: View {
    let sections: [AppSection]
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Home reaches the other sections through its own links (All photos, spells), so there the
    /// bar is only the search button, on the trailing side.
    private var searchOnly: Bool { router.section == .home }
    /// All photos shows just a home button on the leading side, and the jump list button and search on the trailing side.
    private var homeAndSearch: Bool { router.section == .allPhotos }

    var body: some View {
        HStack(spacing: 10) {
            if homeAndSearch {
                HomeOrb { selectSection(.home) }
                Spacer(minLength: 0)
                JumpOrb { router.allPhotosJumpRequest &+= 1 }
            } else if searchOnly {
                Spacer(minLength: 0)
            } else {
                dial.transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .trailing)))
            }
            SearchOrb { router.openSearch() }
        }
        .animation(
            reduceMotion ? .easeInOut(duration: 0.2) : Motion.snappy, value: router.section == .home || homeAndSearch)
    }

    private var dial: some View {
        DialStrip(
            items: sections, current: router.section, title: \.dialName, icon: \.barIcon,
            label: "Sections", select: selectSection
        )
        .padding(5)
        .frame(height: DialStyle.height)
        .barGlass(Capsule())
        .contentShape(Capsule())
    }

    private func selectSection(_ s: AppSection) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : Motion.snappy) { router.go(s) }
        Haptics.tick()
    }
}

/// Items in equal-width slots. A soft glass lens sits behind the current one and slides to the
/// new one when it changes (it crossfades under Reduce Motion). Tap an item or swipe to change it.
/// One adjustable VoiceOver element.
private struct DialStrip<Item: Identifiable & Hashable>: View {
    let items: [Item]
    let current: Item
    let title: (Item) -> String
    /// SF Symbol base name per item.
    let icon: (Item) -> String
    /// VoiceOver label for the whole strip.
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
        return Button {
            select(item)
        } label: {
            Image(systemName: icon(item))
                .symbolVariant(isCurrent ? .fill : .none)
                .font(.system(size: 19, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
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
                guard abs(v.translation.width) > swipeThreshold, abs(v.translation.width) > abs(v.translation.height)
                else { return }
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
enum DialStyle {
    static let height: CGFloat = 56
    static let tintOpacity = 0.55
    static let dimmedOpacity = 0.72
    static let strokeOpacity = 0.18
    static let lensOpacity = 0.16
}

extension View {
    /// The bar's surface: dark tint under system glass, hairline stroke.
    func barGlass<S: InsettableShape>(_ shape: S) -> some View {
        background(Color.black.opacity(DialStyle.tintOpacity), in: shape)
            .liquidGlass(in: shape, interactive: false)
            .overlay(shape.strokeBorder(.white.opacity(DialStyle.strokeOpacity), lineWidth: 1))
    }
}

extension AppSection {
    /// VoiceOver value: All photos reads as "Library".
    var dialName: String { self == .allPhotos ? "Library" : title }
    /// Outline symbol; the current section shows its filled variant.
    var barIcon: String {
        switch self {
        case .allPhotos: "photo.on.rectangle"
        case .home: "house"
        case .people: "person.2"
        case .search: "magnifyingglass"
        }
    }
}

/// Round search button in the same dark glass as the bar.
struct SearchOrb: View {
    var size = DialStyle.height
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .barGlass(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Search")
        .accessibilityHint("Search your library by meaning, people, places and dates")
    }
}

/// Round button that opens a jump list, in the same dark glass as the bar.
struct JumpOrb: View {
    var hint = "Shows every month by year"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "calendar")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: DialStyle.height, height: DialStyle.height)
                .barGlass(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Jump to")
        .accessibilityHint(hint)
    }
}

/// Round button that opens the current memory's date in All photos; it wears All photos' icon.
struct TimelineOrb: View {
    var label = "All photos"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: AppSection.allPhotos.barIcon)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: DialStyle.height, height: DialStyle.height)
                .barGlass(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityHint("Opens this date in All photos")
    }
}

/// Round home button in the same dark glass as the bar.
/// Round button on a pushed page that goes back one page. By default its icon matches the page underneath.
struct BackOrb: View {
    var icon: String? = nil
    /// The page underneath, for a page that isn't on a stack itself.
    var target: BackTarget? = nil
    /// For a page that leaves in its own way.
    var action: (() -> Void)? = nil
    /// Whether the swipe from the edge does `action` too, instead of sliding the page away.
    var swipeActs = UIDevice.current.userInterfaceIdiom == .phone

    @Environment(Router.self) private var router
    @Environment(Session.self) private var session
    @Environment(\.inSearchStack) private var inSearchStack
    @Environment(\.stackSection) private var stackSection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let section = inSearchStack ? .search : (stackSection ?? router.section)
        let path = inSearchStack ? router.searchPath : router.paths[section] ?? []
        // The Viewer's own button has a target, and leads to the page under it.
        let toPhoto = self.target == nil && !inSearchStack && router.leadsToPhoto(from: path, in: section)
        let target = toPhoto ? .photo : target ?? BackTarget.below(path: path, root: section)
        let back = {
            Haptics.tick()
            if toPhoto {
                return SpellPassage.backToPhoto(router, removed: session.actions.removedIDs, reduceMotion: reduceMotion)
            }
            if let action { return action() }
            withAnimation(reduceMotion ? Motion.fade : Motion.snappy) {
                if inSearchStack { _ = router.searchPath.popLast() } else { router.pop(in: section) }
            }
        }
        // A page opened out of an object on the iPad's table: the swipe closes it there, as the button does.
        let closesOntoObject =
            self.target == nil && !toPhoto && !inSearchStack && section == .home && router.padHole?.holds(path) == true
        Button {
            back()
        } label: {
            Image(systemName: toPhoto ? target.icon : icon ?? target.icon)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: DialStyle.height, height: DialStyle.height)
                .barGlass(Circle())
                .contentShape(Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .background {
            if let action, self.target == nil, !toPhoto, !inSearchStack, !reduceMotion, swipeActs {
                TileSwipeBack(action: action).accessibilityHidden(true)
            } else if closesOntoObject {
                TileSwipeBack { back() }.accessibilityHidden(true)
            }
        }
        .accessibilityLabel(
            target.title == AppSection.home.title && (self.target != nil || section == .home)
                ? "Home" : "Back to \(target.title)")
    }
}

struct HomeOrb: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "house")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: DialStyle.height, height: DialStyle.height)
                .barGlass(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Home")
    }
}
