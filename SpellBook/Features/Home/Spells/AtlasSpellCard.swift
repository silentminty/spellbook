import SwiftUI

struct AtlasSpellCard: View {
    let size: SpellTileSize
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.motionRests) private var rests
    @Environment(\.padHoleObject) private var padHoleObject
    @State private var appeared = false
    /// Any part on screen: the earth is drawn. Enough of it on screen: the turn may start, so nobody misses it.
    @State private var visible = false
    @State private var inView = false
    @State private var tile = SpellTile()

    private var store: AtlasStore { session.atlas }
    private var active: Bool {
        appeared && visible && scenePhase == .active && !router.arrangingHome && router.showsRoot(of: .home)
    }
    private var turnRequest: Int? {
        active && !rests && inView && store.tileOpening != nil ? store.libraryRevision : nil
    }
    private var line: String? { store.library?.coverage.tileLine }

    var body: some View {
        let _ = describeTile()
        Button {
            router.open(outOf: padHoleObject) {
                SpellCaster.openAtlas(at: store.tilePoint, from: tile, router: router)
            }
        } label: {
            SpellCardShell(size: size, glass: false) {
                Scene(
                    tile: tile, size: size, library: store.library, revision: store.libraryRevision,
                    place: store.displayedTilePlace, restingPoint: store.tilePoint ?? GeoPoint(lat: 0, lon: 0),
                    home: store.home,
                    turnRevision: store.tileTurnRevision,
                    active: active, rests: rests, stillOnScreen: router.arrangingHome && visible,
                    reduceMotion: reduceMotion
                )
                .allowsHitTesting(false)
                .overlay { SpellPhotoShade().allowsHitTesting(false) }
                .overlay(alignment: .bottomLeading) {
                    paddedTitle
                }
            }
        }
        .buttonStyle(.plain)
        .spellTile(tile, of: .passport)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Atlas" + (line.map { ": \($0)" } ?? ""))
        .accessibilityAddTraits(.isButton)
        .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
        .onScrollVisibilityChange(threshold: 0.4) { inView = $0 }
        .onAppear { appeared = true }
        .onDisappear {
            appeared = false
            store.cancelTileTurn()
        }
        .onChange(of: turnRequest, initial: true) {
            if turnRequest != nil { store.turnTile() } else if !active || rests { store.cancelTileTurn() }
        }
    }

    /// What the flight to the page and back needs to know about the tile.
    private func describeTile() {
        tile.cover = AnyView(SpellPhotoShade().overlay(alignment: .bottomLeading) { paddedTitle })
    }

    private var paddedTitle: some View {
        titleBlock
            .padding(.horizontal, size == .small ? 14 : 18)
            .padding(.bottom, size == .large ? 16 : 12)
    }

    private var titleBlock: some View {
        let font: Font =
            switch size {
            case .large: .title3
            case .wide: .headline
            case .small: .subheadline
            }
        return VStack(alignment: .leading, spacing: 4) {
            Label(line ?? " ", systemImage: SpellLore.emblem(.passport))
                .labelStyle(SpellKickerLabelStyle())
                .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
                .lineLimit(1).minimumScaleFactor(0.8)
            Text(SpellID.passport.title).font(font.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
    }

    private struct Scene: UIViewRepresentable {
        let tile: SpellTile
        let size: SpellTileSize
        let library: Atlas.Library?
        let revision: Int
        let place: Atlas.TilePlace?
        let restingPoint: GeoPoint
        let home: GeoPoint?
        let turnRevision: Int
        let active: Bool
        /// A turn under way stands still, and goes on afterwards.
        let rests: Bool
        /// Being arranged but in sight, so a new tile size is still drawn.
        let stillOnScreen: Bool
        let reduceMotion: Bool

        func makeUIView(context: Context) -> AtlasTileScene {
            let view = AtlasTileScene(size: size, turnRevision: turnRevision)
            tile.drawing = view
            return view
        }

        func updateUIView(_ view: AtlasTileScene, context: Context) {
            view.update(
                size: size, library: library, revision: revision, place: place, restingPoint: restingPoint, home: home,
                turnRevision: turnRevision,
                active: active, rests: rests, stillOnScreen: stillOnScreen, reduceMotion: reduceMotion)
        }

        static func dismantleUIView(_ view: AtlasTileScene, coordinator: ()) { view.stop() }
    }
}
