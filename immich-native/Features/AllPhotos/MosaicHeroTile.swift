import SwiftUI

/// Which photo each visible hero shows. The grid owns one of these and one timer task that calls `tick`;
/// the tiles only read it. Nothing here runs per frame: a tile reports its position when it moves, and
/// the timer touches at most two heroes every few seconds.
@Observable final class HeroClock {
    static let interval: Duration = .seconds(3)
    static let fade: Double = 0.8
    static let maxAnimating = 2

    /// Index into the picks being shown, per month bucket id. Absent means the first pick.
    private(set) var shown: [String: Int] = [:]
    /// Heroes in the lazy stack: how many picks they have and their vertical center in the viewport.
    /// Not observed: tiles report here while scrolling and must not re-render for it.
    @ObservationIgnored private var pickCounts: [String: Int] = [:]
    @ObservationIgnored private var midYs: [String: CGFloat] = [:]

    func index(_ id: String, picks: Int) -> Int { min(shown[id] ?? 0, max(0, picks - 1)) }

    func appeared(_ id: String, picks: Int) { pickCounts[id] = picks }
    func moved(_ id: String, midY: CGFloat) { midYs[id] = midY }
    func gone(_ id: String) { pickCounts[id] = nil; midYs[id] = nil }

    /// The heroes to advance now: on screen, nearest the viewport center first, at most `maxAnimating`.
    func animating(viewportHeight: CGFloat) -> [String] {
        let candidates = pickCounts.compactMap { id, picks in midYs[id].map { (id: id, picks: picks, midY: $0) } }
        return Self.nearestCenter(candidates, viewportHeight: viewportHeight)
    }

    /// Of the heroes with more than one pick that are on screen, the `maxAnimating` nearest the viewport's center.
    /// Shared by the SwiftUI grid and the collection-view grid, which keep their heroes in different places.
    static func nearestCenter(_ heroes: [(id: String, picks: Int, midY: CGFloat)], viewportHeight: CGFloat) -> [String] {
        let center = viewportHeight / 2
        return heroes
            .filter { $0.picks > 1 && $0.midY > 0 && $0.midY < viewportHeight }
            .map { (id: $0.id, distance: abs($0.midY - center)) }
            .sorted { $0.distance < $1.distance }
            .prefix(maxAnimating)
            .map(\.id)
    }

    /// Show the next pick of each hero in `ids`, crossfading.
    func advance(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        withAnimation(.easeInOut(duration: Self.fade)) {
            for id in ids {
                guard let picks = pickCounts[id] else { continue }
                shown[id] = ((shown[id] ?? 0) + 1) % picks
            }
        }
    }

    /// Back to the resting photo (Reduce Motion, or the grid left Months).
    func reset() { if !shown.isEmpty { shown = [:] } }
}

/// The 2×2 tile of a month in the mosaic: it crossfades through up to three of the month's photos.
/// One VoiceOver element; activating it opens the Viewer at the photo on show.
struct MosaicHeroTile: View {
    let bucketID: String
    let title: String
    let picks: [Asset]
    let count: Int
    let size: CGFloat
    let clock: HeroClock
    let selection: SelectionModel
    let actions: GridRowActions

    @Environment(Session.self) private var session
    @Environment(\.zoomNamespace) private var ns

    private let radius = ZoomLevel.months.tileRadius

    var body: some View {
        let i = clock.index(bucketID, picks: picks.count)
        let shown = picks[i]
        ZStack {
            AssetImage(id: shown.id, thumbhash: shown.thumbhash, size: .preview, progressive: true)
                .id(shown.id)
                .transition(.opacity)
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomLeading) { chip }
        .overlay { if selection.isSelecting { selectionOverlay(selection.contains(shown.id)) } }
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        // Only the first pick is unique in the grid; the others also have a tile in the flow.
        .zoomSource(i == 0 ? shown.id : "hero-\(bucketID)", ns)
        .onTapGesture { actions.tap(shown) }
        .onLongPressGesture(minimumDuration: 0.35) { actions.longPress(shown) }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("gridViewport")).midY } action: { clock.moved(bucketID, midY: $0) }
        .onAppear {
            clock.appeared(bucketID, picks: picks.count)
            session.pipeline.prefetch(picks.map(\.id), .preview)
        }
        .onDisappear { clock.gone(bucketID) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Highlights of \(title), \(picks.count) \(picks.count == 1 ? "photo" : "photos")")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { actions.tap(shown) }
    }

    /// A small dark chip with the app's four-point star and the month's photo count.
    private var chip: some View {
        HStack(spacing: 4) {
            FourPointStar().fill(.white).frame(width: 10, height: 10)
            Text(count.formatted()).font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(.white)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Capsule().fill(.black.opacity(0.5)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 0.5))
        .padding(8)
        .accessibilityHidden(true)
    }

    private func selectionOverlay(_ on: Bool) -> some View {
        ZStack(alignment: .bottomTrailing) {
            if on {
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.black.opacity(0.25))
                RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.white, lineWidth: 2)
            }
            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 22, weight: .semibold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(on ? .black : .white, on ? Color.white : .clear)
                .shadow(color: .black.opacity(0.5), radius: 3)
                .padding(6)
        }
    }
}

/// A slim four-point star: concave sides pulled toward the middle.
nonisolated struct FourPointStar: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let pull = 0.09
        func control(_ dx: Double, _ dy: Double) -> CGPoint {
            CGPoint(x: c.x + dx * rect.width * pull, y: c.y + dy * rect.height * pull)
        }
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: c.y), control: control(1, -1))
        p.addQuadCurve(to: CGPoint(x: c.x, y: rect.maxY), control: control(1, 1))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: c.y), control: control(-1, 1))
        p.addQuadCurve(to: CGPoint(x: c.x, y: rect.minY), control: control(-1, -1))
        p.closeSubpath()
        return p
    }
}

enum MosaicParallax {
    /// Sideways shift for a header whose top edge is `minY` points below the viewport's top. Always toward
    /// the trailing side (0…60 pt), so the word never slides off the leading edge; months alternate between a
    /// full and a half-speed drift (`direction` 1 or −1) for a sense of depth. It settles flush at the top.
    static func shift(minY: CGFloat, direction: CGFloat) -> CGFloat {
        min(60, max(0, (direction < 0 ? 0.075 : 0.15) * minY))
    }
}

/// The huge thin month or year word of the mosaic, with its info line. The word shifts sideways with the
/// header's distance from the top of the viewport (a panorama effect, alternating by `direction`), computed
/// at render time so scrolling never re-runs this view's body. Under Reduce Motion it stays put.
struct MosaicWordHeader<Trailing: View>: View {
    let word: String
    let size: CGFloat
    /// +1 or −1: which way the word drifts as the header moves down the screen.
    let direction: CGFloat
    let line: Text
    let accessibilityTitle: String
    let onTap: () -> Void
    @ViewBuilder let trailing: Trailing

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let still = reduceMotion
        let dir = direction
        VStack(alignment: .leading, spacing: 2) {
            Text(word)
                .font(.system(size: size, weight: .thin))
                .tracking(-size * 0.045)
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(maxWidth: .infinity, minHeight: size, maxHeight: size, alignment: .leading)
                .offset(x: -size * 0.05)
                .visualEffect { content, proxy in
                    content.offset(x: still ? 0 : MosaicParallax.shift(minY: proxy.frame(in: .named("gridViewport")).minY, direction: dir))
                }
                .contentShape(Rectangle())
                .onTapGesture(perform: onTap)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityTitle)
                .accessibilityHint("Opens the jump list")
                .accessibilityAddTraits([.isHeader, .isButton])
            HStack(alignment: .center) {
                line
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Tokens.textSecondary)
                    .tabular()
                    .accessibilityHidden(true)
                Spacer(minLength: 8)
                trailing
            }
            .frame(minHeight: 24)
        }
        .padding(.top, 20).padding(.bottom, 8)
    }
}
