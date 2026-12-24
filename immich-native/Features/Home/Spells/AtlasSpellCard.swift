import SwiftUI

struct AtlasSpellCard: View {
    let size: SpellTileSize
    let covered: Bool

    @Environment(\.spellBookArt) private var bookArt

    var body: some View {
        if bookArt {
            StandInSpellCard(spell: .passport, size: size)
        } else {
            AtlasTile(size: size, covered: covered)
        }
    }
}

private struct AtlasTile: View {
    let size: SpellTileSize
    let covered: Bool

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    /// Any part on screen: the earth is drawn. Enough of it on screen: the turn may start, so nobody misses it.
    @State private var visible = false
    @State private var inView = false

    private var store: AtlasStore { session.atlas }
    private var active: Bool {
        appeared && visible && scenePhase == .active && !covered && !router.showSearch
            && router.section == .home && router.paths[.home, default: []].isEmpty && router.viewer == nil
    }
    private var turnRequest: Int? { active && inView && store.tileOpening != nil ? store.libraryRevision : nil }
    private var line: String? { store.library?.coverage.tileLine }

    var body: some View {
        Button {
            SpellCaster.openAtlas(at: store.tilePoint, router: router)
        } label: {
            SpellCardShell(size: size, glass: false) {
                Scene(size: size, pipeline: session.pipeline, library: store.library, revision: store.libraryRevision,
                      place: store.displayedTilePlace, restingPoint: store.tilePoint ?? GeoPoint(lat: 0, lon: 0), home: store.detectedHome,
                      turnRevision: store.tileTurnRevision,
                      active: active, reduceMotion: reduceMotion)
                    .allowsHitTesting(false)
                    .overlay { SpellPhotoShade().allowsHitTesting(false) }
                    .overlay(alignment: .bottomLeading) {
                        titleBlock
                            .padding(.horizontal, size == .small ? 14 : 18)
                            .padding(.bottom, size == .large ? 16 : 12)
                    }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(size.labelPrefix)Atlas" + (line.map { ": \($0)" } ?? ""))
        .accessibilityAddTraits(.isButton)
        .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
        .onScrollVisibilityChange(threshold: 0.4) { inView = $0 }
        .onAppear { appeared = true }
        .onDisappear {
            appeared = false
            store.cancelTileTurn()
        }
        .onChange(of: turnRequest, initial: true) {
            if turnRequest != nil { store.turnTile() }
            else if !active { store.cancelTileTurn() }
        }
    }

    private var titleBlock: some View {
        let font: Font = switch size {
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
        let size: SpellTileSize
        let pipeline: ImagePipeline
        let library: Atlas.Library?
        let revision: Int
        let place: Atlas.TilePlace?
        let restingPoint: GeoPoint
        let home: GeoPoint?
        let turnRevision: Int
        let active: Bool
        let reduceMotion: Bool

        func makeUIView(context: Context) -> AtlasTileScene {
            AtlasTileScene(size: size, pipeline: pipeline, turnRevision: turnRevision)
        }

        func updateUIView(_ view: AtlasTileScene, context: Context) {
            view.update(library: library, revision: revision, place: place, restingPoint: restingPoint, home: home,
                        turnRevision: turnRevision,
                        active: active, reduceMotion: reduceMotion)
        }

        static func dismantleUIView(_ view: AtlasTileScene, coordinator: ()) { view.stop() }
    }
}
