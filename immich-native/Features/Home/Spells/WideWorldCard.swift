import SwiftUI

/// The Bento tile shows today's place, slowly turning. A Book page keeps the stand-in art.
struct WideWorldCard: View {
    let size: SpellTileSize
    let covered: Bool
    @Environment(\.spellBookArt) private var bookArt

    var body: some View {
        if bookArt {
            StandInSpellCard(spell: .wideWorld, size: size)
        } else {
            WideWorldTileView(size: size, covered: covered)
        }
    }
}

private struct WideWorldTileView: View {
    let size: SpellTileSize
    let covered: Bool
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var scale
    @State private var visible = false
    @State private var picture: Picture?

    private struct Picture {
        let id: String
        /// The longest side it was asked for.
        let pixels: Int
        let image: UIImage
    }

    /// The longest side a picture for the tile is decoded at.
    private static let maxPixel = 6144

    private var onScreen: Bool {
        visible && !covered && scene == .active && router.section == .home
            && router.paths[.home, default: []].isEmpty && !router.showSearch && router.viewer == nil
    }

    var body: some View {
        let photo = session.wideWorld.today
        let line = photo.map { WideWorldTile.line(for: $0, place: session.wideWorld.name(for: $0)?.title) }
        Button {
            SpellCaster.openWideWorld(assetID: photo?.id, router: router)
        } label: {
            SpellCardShell(size: size, glass: false) {
                GeometryReader { geometry in
                    let bounds = geometry.size
                    let motion = photo.map {
                        WideWorldTile.Motion(size: size, width: bounds.width, height: bounds.height,
                                             ratio: $0.ratio, isSphere: $0.isPhotoSphere)
                    }
                    let pixels = motion.map { min(Self.maxPixel, Int((max($0.photoWidth, $0.photoHeight) * scale).rounded(.up))) } ?? 0
                    ZStack {
                        LinearGradient(colors: [Color(hex: 0x1E3A5F), Color(hex: 0x0B1626)], startPoint: .top, endPoint: .bottom)
                        if let photo, let motion, let image = image(for: photo, pixels: pixels) {
                            WideWorldTurningPhoto(id: photo.id, image: image, motion: motion,
                                                  running: onScreen && !reduceMotion, still: reduceMotion)
                        }
                        shade
                    }
                    .overlay(alignment: .bottomLeading) { caption(line) }
                    .clipped()
                    .task(id: onScreen ? photo.map { "\($0.id)|\(pixels)" } : nil) {
                        guard onScreen, let photo else { return }
                        await load(photo.id, pixels: pixels)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WideWorldTile.label(line: line, size: size))
        .accessibilityAddTraits(.isButton)
        .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
    }

    /// The best there is without waiting, so a new place is never blank. The sharpest cached sizes are the
    /// page's and the Viewer's, too big for Home.
    private func image(for photo: Asset, pixels: Int) -> UIImage? {
        if let picture, picture.id == photo.id { return picture.image }
        return session.pipeline.cached(photo.id, .preview, maxPixel: pixels)
            ?? session.pipeline.cached(photo.id, .preview)
            ?? session.pipeline.cached(photo.id, .thumbnail)
            ?? photo.thumbhash.flatMap { Thumbhash.image(base64: $0) }
    }

    private func load(_ id: String, pixels: Int) async {
        guard pixels > 0, picture?.id != id || (picture?.pixels ?? 0) < pixels else { return }
        for delay in [0, 2000] {
            if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
            if Task.isCancelled { return }
            guard let image = try? await session.pipeline.image(id, .preview, maxPixel: pixels) else { continue }
            if !Task.isCancelled { picture = Picture(id: id, pixels: pixels, image: image) }
            return
        }
    }

    /// Keeps the title readable: from the left on the short wide tile, from the bottom on the others.
    @ViewBuilder private var shade: some View {
        if size == .wide {
            LinearGradient(stops: [.init(color: .black.opacity(0.72), location: 0), .init(color: .black.opacity(0.4), location: 0.45),
                                   .init(color: .clear, location: 0.8)], startPoint: .leading, endPoint: .trailing)
        } else {
            SpellPhotoShade()
        }
    }

    private func caption(_ line: String?) -> some View {
        let font: Font = switch size {
        case .large: .title3
        case .wide: .headline
        case .small: .subheadline
        }
        return VStack(alignment: .leading, spacing: 4) {
            Label { Text(line ?? " ").tabular() } icon: { Image(systemName: SpellLore.emblem(.wideWorld)) }
                .labelStyle(SpellKickerLabelStyle())
                .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            Text(SpellID.wideWorld.title).font(font.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
        .padding(.horizontal, size == .small ? 14 : 18)
        .padding(.bottom, size == .large ? 16 : 12)
    }
}

/// The photo behind the words, moved by one Core Animation animation: nothing in SwiftUI changes while it turns.
private struct WideWorldTurningPhoto: UIViewRepresentable {
    let id: String
    let image: UIImage
    let motion: WideWorldTile.Motion
    let running: Bool
    /// Reduce Motion: the middle of the photo, standing still.
    let still: Bool

    func makeUIView(context: Context) -> TurningView { TurningView() }

    func updateUIView(_ view: TurningView, context: Context) {
        view.show(image, id: id, motion: motion, running: running, still: still)
    }

    final class TurningView: UIView {
        private static let key = "turn"
        /// Holds the photo, or two copies of a 360° photo.
        private let strip = CALayer()
        private let copies = [CALayer(), CALayer()]
        private var id: String?
        private var motion: WideWorldTile.Motion?
        private var running = false
        private var still = false
        /// Seconds of turning so far, not counting the current run.
        private var elapsed = 0.0
        /// When the current run began; nil while standing.
        private var began: CFTimeInterval?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            clipsToBounds = true
            for copy in copies {
                copy.contentsGravity = .resize
                strip.addSublayer(copy)
            }
            layer.addSublayer(strip)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        func show(_ image: UIImage, id: String, motion: WideWorldTile.Motion, running: Bool, still: Bool) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            for copy in copies { copy.contents = image.cgImage }
            if self.id != id {
                stop()
                self.id = id
                self.motion = motion
                elapsed = motion.start
            } else if let old = self.motion, old != motion {
                // A new tile size: stay as far through the movement.
                stop()
                elapsed = old.cycle > 0 ? elapsed.truncatingRemainder(dividingBy: old.cycle) / old.cycle * motion.cycle : motion.start
                self.motion = motion
            }
            self.running = running
            self.still = still
            setNeedsLayout()
            apply()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            apply()
        }

        /// Leaving the window drops animations, so the time is kept and the movement starts again from there.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        private func apply() {
            guard let motion, bounds.width > 0 else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            let scale = max(1, traitCollection.displayScale)
            // Whole pixels, so the two copies of a 360° photo meet.
            let width = (motion.photoWidth * scale).rounded() / scale
            let top = (bounds.height - motion.photoHeight) / 2
            for (i, copy) in copies.enumerated() {
                copy.isHidden = i > 0 && !motion.wraps
                copy.frame = CGRect(x: Double(i) * width, y: 0, width: width, height: motion.photoHeight)
            }
            // Also while turning: the tile's height can change on its own.
            strip.position.y = bounds.height / 2
            let turns = running && window != nil && motion.cycle > 0
            if !turns || strip.animation(forKey: Self.key) == nil {
                stop()
                let x = still ? motion.middle : motion.offset(at: elapsed)
                strip.frame = CGRect(x: x, y: top, width: width * (motion.wraps ? 2 : 1), height: motion.photoHeight)
                if turns { start(motion) }
            }
        }

        private func start(_ motion: WideWorldTile.Motion) {
            // The animation moves the strip from its left end, whatever the model position is.
            let left = strip.bounds.width / 2
            let turn = CABasicAnimation(keyPath: "position.x")
            turn.fromValue = left
            turn.toValue = left - motion.travel
            turn.duration = motion.duration
            turn.autoreverses = !motion.wraps
            turn.repeatCount = .infinity
            turn.timingFunction = CAMediaTimingFunction(name: .linear)
            turn.timeOffset = elapsed.truncatingRemainder(dividingBy: motion.cycle)
            turn.isRemovedOnCompletion = false
            strip.add(turn, forKey: Self.key)
            began = CACurrentMediaTime()
        }

        private func stop() {
            if let began { elapsed += CACurrentMediaTime() - began }
            began = nil
            strip.removeAnimation(forKey: Self.key)
        }
    }
}
