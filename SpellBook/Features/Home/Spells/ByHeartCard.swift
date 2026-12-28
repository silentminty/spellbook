import SwiftUI

/// The By heart spell on Home. Spec: `docs/spells/by-heart.md`, "Home tile (Bento)".
///
/// The photo fills the tile. Each time the app is opened, the old photo fades into a new favorite in grey, the little
/// heart in the title block turns pink and beats, and the color spreads from it over the whole tile. Then it stands
/// still. A tap opens the page on the tile's photo.
struct ByHeartSpellCard: View {
    let size: SpellTileSize

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.motionRests) private var rests
    @Environment(\.padHoleObject) private var padHoleObject

    /// A favorite and the face found in it, as the tile draws it.
    private struct Shown {
        let landing: ByHeartStore.Landing
        let face: CGRect?
    }

    private static let space = "byHeartTile"

    /// 0 is grey, 1 is all color and the tile at rest. The one value the arrival animates.
    @State private var progress: Double = 1
    /// The old photo, kept on top while it fades into the new one.
    @State private var held: Shown?
    @State private var heldOpacity: Double = 0
    @State private var face: CGRect?
    @State private var heartCenter: CGPoint?
    @State private var appeared = false
    @State private var visible = false
    @State private var arrival: Task<Void, Never>?
    @State private var tile = SpellTile()

    private var store: ByHeartStore { session.byHeart }

    /// Nil until the store has its first favorite. The tile keeps its place without a photo, so Home doesn't reshuffle.
    private var landing: ByHeartStore.Landing? { store.current }

    /// The tile brings a favorite once it is on screen and the app is in front: when one is owed since the app was
    /// opened, or when it has none (the first one, or the one on show lost its heart). Never while a page covers it.
    private var shouldArrive: Bool {
        appeared && visible && scenePhase == .active && router.viewer == nil && !router.showsByHeart
            // At rest a tile still gets its first photo, so it isn't left empty.
            && (!rests || store.current == nil) && store.next != nil
            && (store.tileOpening != nil || store.current == nil)
    }
    /// An arrival under way is cut short: Home is being arranged, or nobody sees it behind another section. While Home
    /// scrolls, or a page comes over it, it plays its last seconds; stopping it there would show as a jump.
    private var cutsShort: Bool { router.arrangingHome || router.section != .home }

    private var line: String? { store.count > 0 ? SpellSubtitle.favorites(store.count) : nil }

    var body: some View {
        Button(action: cast) {
            SpellCardShell(size: size, glass: false) {
                GeometryReader { geometry in
                    let _ = describeTile(geometry.size)
                    photoStack(size: geometry.size)
                        .overlay { SpellPhotoShade() }
                }
                .overlay(alignment: .bottomLeading) {
                    paddedTitle(
                        ByHeartTileHeart(progress: progress).onGeometryChange(for: CGPoint.self) { proxy in
                            let frame = proxy.frame(in: .named(Self.space))
                            return CGPoint(x: frame.midX, y: frame.midY)
                        } action: {
                            heartCenter = $0
                        })
                }
                .coordinateSpace(name: Self.space)
            }
        }
        .buttonStyle(.plain)
        .spellTile(tile, of: .silver)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(SpellID.silver.title)" + (line.map { ": \($0)" } ?? ""))
        .accessibilityAddTraits(.isButton)
        .task(id: faceKey) {
            guard let image = landing?.image else {
                face = nil
                return
            }
            let detected = await KnownFaces.largest(in: image)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { face = detected }
        }
        .onScrollVisibilityChange(threshold: 0.4) { visible = $0 }
        .onAppear { appeared = true }
        .onDisappear {
            appeared = false
            finishArrival()
        }
        .onChange(of: scenePhase) { if scenePhase == .background { finishArrival() } }
        .onChange(of: cutsShort) { if cutsShort { finishArrival() } }
        .onChange(of: shouldArrive, initial: true) { if shouldArrive { bring() } }
    }

    /// Changes when the photo on show does, or when a better picture of it arrives.
    private var faceKey: String {
        "\(landing?.photo.id ?? "")-\(landing?.image.map { "\(ObjectIdentifier($0).hashValue)" } ?? "")"
    }

    // MARK: Photo

    private func photoStack(size tile: CGSize) -> some View {
        let heart = heartCenter ?? CGPoint(x: 24, y: tile.height - 40)
        return ZStack {
            if let landing {
                ByHeartTileLayers(
                    progress: progress, photo: photo(landing, face: face, size: tile), heart: heart, size: tile)
            }
            if let held {
                photo(held.landing, face: held.face, size: tile).opacity(heldOpacity)
            }
        }
        .frame(width: tile.width, height: tile.height)
        .clipped()
    }

    private func photo(_ landing: ByHeartStore.Landing, face: CGRect?, size: CGSize) -> ByHeartPhoto {
        let look = ByHeartLooks.look(for: landing.photo)
        return ByHeartPhoto(
            image: landing.image, placeholder: look.placeholder, face: face, size: size,
            isVideo: landing.photo.isVideo, anchor: Self.faceAnchor)
    }

    /// What the flight to the page and back needs to know about the tile.
    private func describeTile(_ box: CGSize) {
        tile.anchor.cornerRadius = size.radius
        tile.anchor.pose = landing.flatMap { landing in
            landing.image.map {
                PhotoFlightPose(
                    assetID: landing.photo.id, image: $0,
                    frame: ByHeartPhoto.crop($0, face: face, size: box, anchor: Self.faceAnchor))
            }
        }
        tile.cover = AnyView(
            SpellPhotoShade().overlay(alignment: .bottomLeading) { paddedTitle(ByHeartTileHeart(progress: 1)) })
    }

    /// Leaves room for the title below the face.
    private static let faceAnchor = CGPoint(x: 0.5, y: 0.35)

    // MARK: Title block

    private func paddedTitle(_ heart: some View) -> some View {
        titleBlock(heart)
            .padding(.horizontal, size == .small ? 14 : 18)
            .padding(.bottom, size == .large ? 16 : 12)
    }

    private func titleBlock(_ heart: some View) -> some View {
        let font: Font =
            switch size {
            case .large: .title3
            case .wide: .headline
            case .small: .subheadline
            }
        return VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(line ?? " ").tabular()
            } icon: {
                heart
            }
            .labelStyle(SpellKickerLabelStyle())
            .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            .lineLimit(1).minimumScaleFactor(0.8)
            Text(SpellID.silver.title).font(font.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
    }

    // MARK: Arriving

    /// Brings a new favorite, with its arrival unless Reduce Motion is on: then the old photo only crossfades into the
    /// new one, in color. No haptics: nobody pushed anything.
    private func bring() {
        guard arrival == nil else { return }
        let animated = !reduceMotion && !rests
        let old = landing.map { Shown(landing: $0, face: face) }
        // All at once, so the tile never draws the new photo in color before it is grey.
        held = old
        heldOpacity = old == nil ? 0 : 1
        face = nil
        if animated { progress = 0 }
        guard store.arrive() != nil else {
            held = nil
            progress = 1
            return
        }
        store.tileOpening = nil
        arrival = Task {
            withAnimation(.easeOut(duration: ByHeartMotion.tileFadeDuration)) { heldOpacity = 0 }
            do { try await Task.sleep(for: .seconds(ByHeartMotion.tileFadeDuration)) } catch { return }
            held = nil
            if animated {
                await waitForPhoto()
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: ByHeartMotion.tileColorDuration)) { progress = 1 }
                do { try await Task.sleep(for: .seconds(ByHeartMotion.tileColorDuration)) } catch { return }
            }
            arrival = nil
        }
    }

    /// The color waits a moment for a photo that is still loading, so it doesn't spread over a blur.
    private func waitForPhoto() async {
        var waited = 0.0
        while store.current != nil, store.current?.image == nil, waited < ByHeartMotion.tileImageWait {
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            waited += 0.05
        }
    }

    /// Leaves an arrival that is under way (the tile went off screen, or the app went to the background): the tile
    /// stands in full color on the favorite it had reached.
    private func finishArrival() {
        guard arrival != nil || progress < 1 || held != nil else { return }
        arrival?.cancel()
        arrival = nil
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            progress = 1
            held = nil
            heldOpacity = 0
        }
    }

    private func cast() {
        router.open(outOf: padHoleObject) {
            SpellCaster.openByHeart(opening: .standingStill, from: tile, router: router)
        }
    }
}

// MARK: - Layers

/// The photo in grey with its color spreading over it from the title block's heart. The only thing that changes while
/// it arrives is `progress`, which SwiftUI animates inside this view. At full color no mask is left.
private struct ByHeartTileLayers: View, Animatable {
    var progress: Double
    let photo: ByHeartPhoto
    /// Where the spread begins, and the tile it has to cover.
    let heart: CGPoint
    let size: CGSize

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        if progress >= 1 {
            photo
        } else {
            ZStack {
                photo
                    .saturation(ByHeartMotion.tileGreySaturation)
                    .colorMultiply(Color(white: ByHeartMotion.tileGreyBrightness))
                    .contrast(ByHeartMotion.tileGreyContrast)
                photo.mask { spreadMask }
            }
        }
    }

    /// A circle around the heart, solid inside and fading out over 110 pt at its edge. It grows until its solid part
    /// has passed the farthest corner.
    private var spreadMask: some View {
        let spread = ByHeartMotion.tileSpread(progress: progress, reach: ByHeartMotion.reach(from: heart, in: size))
        let radius = max(spread.radius, 0.001)
        return Rectangle().fill(
            RadialGradient(
                stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black, location: min(1, spread.solid / radius)),
                    .init(color: .clear, location: 1),
                ],
                center: UnitPoint(x: heart.x / max(size.width, 1), y: heart.y / max(size.height, 1)),
                startRadius: 0, endRadius: radius))
    }
}

/// The title block's heart. At rest it has the color of every other tile's icon; it turns pink only for its beat.
private struct ByHeartTileHeart: View, Animatable {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Image(systemName: SpellLore.emblem(.silver))
            .foregroundStyle(
                Tokens.textSecondary
                    .mix(
                        with: Color(hex: ByHeartMotion.pinkHeart),
                        by: ByHeartMotion.tileHeartPinkness(progress: progress))
            )
            .scaleEffect(ByHeartMotion.tileHeartScale(progress: progress))
    }
}
