import SwiftUI

/// Live portraits: today's portrait behind a lenticular plate that turns with the phone's tilt and shows the
/// moment for it. Nothing moves under Reduce Motion, while the card is off screen, or while Home rests (`motionRests`).
struct LivePortraitsCard: View {
    let size: SpellTileSize
    /// Today's portrait. Nil when there is none to show.
    let portrait: Asset?
    /// How many Live Photos there are.
    let count: Int
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.motionRests) private var rests
    @Environment(\.padHoleObject) private var padHoleObject
    @State private var onScreen = false
    @State private var driver = LenticularDriver()
    @State private var tile = SpellTile()
    @State private var plateFrames: (id: String, images: [UIImage])?

    private struct PlateKey: Equatable { let id: String?; let go: Bool }

    /// Whether the plate turns: on screen, app active, Viewer closed, Reduce Motion off.
    private var plateRuns: Bool { onScreen && !rests && scenePhase == .active && router.viewer == nil && !reduceMotion }

    var body: some View {
        Button {
            router.open(outOf: padHoleObject) {
                SpellCaster.openLivePortraits(assetID: portrait?.id, from: tile, router: router)
            }
        } label: {
            SpellCardShell(size: size, glass: size != .small || portrait == nil) {
                GeometryReader { g in
                    let _ = describeTile(g.size)
                    plateLayout(portrait, in: g.size)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: size.radius, style: .continuous))
            .hoverEffect(.lift)
        }
        .buttonStyle(.plain)
        .spellTile(tile, of: .livePortraits)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(plateLabel(portrait))
        .accessibilityHint("Opens the gallery wall with this portrait in front.")
        .accessibilityAddTraits(.isButton)
        .onScrollVisibilityChange(threshold: 0.4) { onScreen = $0 }
        .onDisappear { onScreen = false }
        .task(id: plateRuns) {
            if plateRuns { await driver.run() }
        }
        .task(id: PlateKey(id: portrait?.id, go: onScreen && !reduceMotion)) {
            guard onScreen, !reduceMotion, let portrait, plateFrames?.id != portrait.id else { return }
            if let images = await LenticularFrames.load(portrait, client: session.client) {
                plateFrames = (portrait.id, images)
            }
        }
    }

    private func plateLabel(_ portrait: Asset?) -> String {
        guard let portrait else { return "Live portraits" }
        let label = LivePortraits.label(for: portrait).replacingOccurrences(of: " · ", with: ", ")
        return "Live portraits: \(label)"
    }

    @ViewBuilder
    private func plateLayout(_ portrait: Asset?, in box: CGSize) -> some View {
        let frames = portrait.flatMap { p in
            plateFrames?.id == p.id ? plateFrames?.images : LenticularFrames.cached(p.id)
        }
        switch size {
        case .large:
            // The plate trailing, the title bottom-leading, like Years ago today's large tile.
            let photo = photoFrame(portrait, in: box).size
            HStack(alignment: .bottom, spacing: 12) {
                titleBlock(portrait, titleFont: .title3)
                Spacer(minLength: 0)
                if let portrait {
                    LenticularPlate(
                        asset: portrait, frames: frames, photoSize: photo, driver: driver, imageSize: .preview)
                }
            }
            .padding(.leading, 18).padding(.trailing, 14).padding(.vertical, 15)
            .frame(width: box.width, height: box.height, alignment: .bottom)
        case .wide:
            // The Bento makes this tile tall (see `SpellID.wideTileHeight`), so the plate is big enough to see.
            let photo = photoFrame(portrait, in: box).size
            HStack(spacing: 12) {
                titleBlock(portrait, titleFont: .headline)
                Spacer(minLength: 0)
                if let portrait {
                    LenticularPlate(
                        asset: portrait, frames: frames, photoSize: photo, driver: driver, imageSize: .preview)
                }
            }
            .padding(.leading, 18).padding(.trailing, 14)
            .frame(width: box.width, height: box.height)
        case .small:
            // The photo is the tile.
            let photo = photoFrame(portrait, in: box).size
            ZStack(alignment: .bottomLeading) {
                if let portrait {
                    LenticularPlate(
                        asset: portrait, frames: frames, photoSize: photo, driver: driver, imageSize: .preview,
                        framed: false
                    )
                    .offset(y: (photo.height - box.height) * Self.lift)
                    .frame(width: box.width, height: box.height)
                }
                smallCover(portrait)
            }
            .frame(width: box.width, height: box.height)
            .clipped()
        }
    }

    /// The shade and the words over the photo on the small tile.
    private func smallCover(_ portrait: Asset?) -> some View {
        SpellPhotoShade().overlay(alignment: .bottomLeading) {
            titleBlock(portrait, titleFont: .subheadline)
                .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
                .padding(.horizontal, 14).padding(.bottom, 12)
        }
    }

    /// Faces are more often in the upper half, so a tall photo sits lower in the small tile by this part of what is cut off.
    private static let lift: CGFloat = 0.2

    /// Where the portrait's photo is on the tile. The plate's gilt rim adds 5 pt around it.
    private func photoFrame(_ portrait: Asset?, in box: CGSize) -> CGRect {
        switch size {
        case .large:
            let photo = Self.fit(portrait?.ratio, maxWidth: box.width * 0.44, maxHeight: box.height - 40)
            return CGRect(
                origin: CGPoint(x: box.width - 19 - photo.width, y: box.height - 20 - photo.height), size: photo)
        case .wide:
            let photo = Self.fit(portrait?.ratio, maxWidth: box.width * 0.5, maxHeight: box.height - 40)
            return CGRect(
                origin: CGPoint(x: box.width - 19 - photo.width, y: (box.height - photo.height) / 2), size: photo)
        case .small:
            let photo = Self.fill(portrait?.ratio, box)
            let extra = photo.height - box.height
            return CGRect(
                origin: CGPoint(x: (box.width - photo.width) / 2, y: extra * Self.lift - extra / 2), size: photo)
        }
    }

    /// What the flight to the page and back needs to know about the tile.
    private func describeTile(_ box: CGSize) {
        let anchor = tile.anchor
        let frame = photoFrame(portrait, in: box)
        anchor.cornerRadius = size == .small ? size.radius : 1
        tile.cover = size == .small ? AnyView(smallCover(portrait)) : nil
        let opening = size == .small ? nil : frame
        // The plate loads the photo itself, so the flight asks for it when it needs it.
        anchor.refresh = { [weak anchor, pipeline = session.pipeline, id = portrait?.id] in
            guard let anchor, anchor.pose == nil || anchor.pose?.assetID != id || anchor.pose?.frame != frame
            else { return }
            guard let id, let image = pipeline.cached(id, .preview) ?? pipeline.cached(id, .thumbnail) else {
                anchor.pose = nil
                return
            }
            anchor.pose = PhotoFlightPose(
                assetID: id, image: image, frame: SpinProjector.fillRect(image: image.size, in: frame),
                opening: opening)
        }
    }

    /// The smallest size of the photo that covers the tile.
    private static func fill(_ ratio: Double?, _ box: CGSize) -> CGSize {
        let r = min(max(ratio.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 0.75, 0.5), 2)
        let width = max(box.width, box.height * r)
        return CGSize(width: width, height: width / r)
    }

    /// The title block: the spell's icon before the portrait's place and month (or the count), then the title.
    private func titleBlock(_ portrait: Asset?, titleFont: Font) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label {
                Text(portrait.map { LivePortraits.label(for: $0) } ?? "\(count.formatted()) Live Photos")
            } icon: {
                Image(systemName: SpellLore.emblem(.livePortraits))
            }
            .labelStyle(SpellKickerLabelStyle())
            .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            .lineLimit(1).minimumScaleFactor(0.8)
            Text("Live portraits").font(titleFont.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    /// The plate's photo size for a photo's shape (kept between a tall and a wide portrait), as large as fits.
    private static func fit(_ ratio: Double?, maxWidth: CGFloat, maxHeight: CGFloat) -> CGSize {
        let r = min(max(ratio.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 0.75, 0.7), 1.3)
        var height = max(20, maxHeight)
        var width = height * r
        if width > maxWidth {
            width = max(20, maxWidth)
            height = width / r
        }
        return CGSize(width: width.rounded(), height: height.rounded())
    }
}
