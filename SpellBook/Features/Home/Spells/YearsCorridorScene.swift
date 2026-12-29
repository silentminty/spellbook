import SwiftUI

/// Where you are in the corridor. Only the views that move with you read `position`, so a swipe doesn't redraw the
/// page around the corridor.
@Observable final class YearsCorridorWalker {
    private(set) var position = 0.0
    /// The year you are at, or walking to.
    private(set) var rest = 0
    /// The year you last arrived at: the sharp photos and the covers follow this one.
    private(set) var settled = 0
    @ObservationIgnored private var hold: Hold?
    /// Counts the walks, so that only the end of the latest one means you stand still.
    @ObservationIgnored private var walks = 0
    @ObservationIgnored private var isWalking = false

    /// A finger on the corridor.
    private struct Hold {
        let start: Int
        /// It keeps to the way it set out, or it would jump when a slanted drag changes its mind.
        let isSideways: Bool
        /// How far the finger went before it counted as a drag.
        let slack: Double
        /// It took hold during a walk, and a short spring catches up with it.
        let isCatchingUp: Bool
    }

    var isHeld: Bool { hold != nil }

    func stand(in corridor: YearsCorridor, at index: Int) {
        hold = nil
        isWalking = false
        rest = corridor.clamped(index)
        settled = rest
        position = corridor.depth(rest)
    }

    func walk(in corridor: YearsCorridor, to index: Int, reduceMotion: Bool) {
        hold = nil
        let target = corridor.clamped(index)
        let depth = corridor.depth(target)
        if target != rest { Haptics.tick() }
        guard !reduceMotion else {
            // One corridor fades into the other.
            withAnimation(Motion.fade) {
                rest = target
                settled = target
                position = depth
            }
            return
        }
        let duration = YearsCorridor.duration(from: position, to: depth)
        rest = target
        walks += 1
        isWalking = true
        // A spring goes on at the speed the finger had.
        withAnimation(.smooth(duration: duration)) {
            position = depth
        } completion: { [self, walks] in
            if walks == self.walks { isWalking = false }
            if rest == target { settled = target }
        }
    }

    func drag(in corridor: YearsCorridor, by translation: CGSize, reduceMotion: Bool) {
        let hold = hold ?? take(translation)
        guard !reduceMotion else { return }
        let travel = YearsCorridor.travel(translation, isSideways: hold.isSideways) - hold.slack
        let target = corridor.position(dragging: travel, from: hold.start)
        var transaction = Transaction(
            animation: hold.isCatchingUp ? .interactiveSpring(response: 0.15, dampingFraction: 1) : nil)
        transaction.tracksVelocity = true
        withTransaction(transaction) { position = target }
    }

    private func take(_ translation: CGSize) -> Hold {
        let isSideways = YearsCorridor.isSideways(translation)
        let taken = Hold(
            start: rest, isSideways: isSideways,
            slack: YearsCorridor.travel(translation, isSideways: isSideways), isCatchingUp: isWalking)
        hold = taken
        return taken
    }

    func release(in corridor: YearsCorridor, by translation: CGSize, reduceMotion: Bool) {
        let hold = hold ?? take(translation)
        let travel = YearsCorridor.travel(translation, isSideways: hold.isSideways)
        walk(in: corridor, to: corridor.index(releasing: travel, from: hold.start), reduceMotion: reduceMotion)
    }
}

/// One year in the corridor: its cover and the words on it.
struct YearsCorridorPhoto: Identifiable, Equatable {
    let index: Int
    let year: Int
    let asset: Asset
    /// "7 years ago"
    let ago: String
    /// "Wednesday, 6:52 PM · Grand Canyon"
    let detail: String
    var id: Int { year }
}

/// The hanging photos. Walking only moves, scales and fades what is already there.
struct YearsCorridorScene: View {
    let corridor: YearsCorridor
    let stage: YearsCorridor.Stage
    let walker: YearsCorridorWalker
    let photos: [YearsCorridorPhoto]
    /// The photo in front was tapped.
    let open: () -> Void
    /// That photo is on its way to or from the Home tile, so it isn't hung here meanwhile.
    var isFrontAway = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var isDragging = false
    /// The year under the pointer.
    @State private var pointed: Int?

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    /// A drag that starts at the left edge is the system's swipe back.
    private static let edge = 24.0

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(photos) { photo in
                hung(photo)
                    .opacity(isFrontAway && photo.index == walker.rest ? 0 : 1)
                    .zIndex(Double(-photo.index))
            }
        }
        // Under Reduce Motion a new year is a new corridor, so that the two crossfade.
        .id(reduceMotion ? walker.rest : 0)
        .transition(.opacity)
        .frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading)
        // Not at the left edge: that is where the system's swipe back starts.
        .contentShape(Rectangle().offset(x: Self.edge))
        // Ahead of the photos' taps: a short drag springs back and opens nothing.
        .highPriorityGesture(drag)
        .gesture(wheel)
        .onChange(of: isDragging) {
            // The system can take a drag away without ending it.
            if !isDragging, walker.isHeld {
                walker.walk(in: corridor, to: walker.rest, reduceMotion: reduceMotion)
            }
        }
        .accessibilityHidden(true)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .updating($isDragging) { _, dragging, _ in dragging = true }
            .onChanged { drag in
                guard drag.startLocation.x >= Self.edge else { return }
                walker.drag(in: corridor, by: drag.translation, reduceMotion: reduceMotion)
            }
            .onEnded { drag in
                guard drag.startLocation.x >= Self.edge else { return }
                walker.release(in: corridor, by: drag.translation, reduceMotion: reduceMotion)
            }
    }

    /// Two fingers on a trackpad, or a mouse wheel, go the way one finger on the screen does.
    private var wheel: CorridorWheel {
        CorridorWheel { translation, phase in
            switch phase {
            case .moved: walker.drag(in: corridor, by: translation, reduceMotion: reduceMotion)
            case .ended: walker.release(in: corridor, by: translation, reduceMotion: reduceMotion)
            case .cancelled:
                if walker.isHeld { walker.walk(in: corridor, to: walker.rest, reduceMotion: reduceMotion) }
            }
        }
    }

    private func hung(_ photo: YearsCorridorPhoto) -> some View {
        let size = stage.photo
        let shape = RoundedRectangle(cornerRadius: 22 * stage.unit, style: .continuous)
        let depth = corridor.depths[photo.index]
        // A photo in the distance lights up under the pointer.
        let isLit = pointed == photo.index && photo.index != walker.rest
        let isSharp = YearsCorridor.isSharp(photo.index, front: walker.settled, reach: isPad ? 3 : 1)
        let picture = AssetImage(
            id: photo.asset.id, thumbhash: photo.asset.thumbhash,
            size: isSharp ? .preview : .thumbnail, progressive: true
        )
        .frame(width: size.width, height: size.height)
        .overlay {
            CorridorFading(walker: walker, depth: depth, opacity: YearsCorridor.darkness) { Color(hex: 0x0A0C1A) }
                .animation(Motion.fade) { $0.opacity(isLit ? 0 : 1) }
        }
        .overlay(alignment: .top) { YearsCorridorTopWords(photo: photo, unit: stage.unit) }
        .overlay(alignment: .bottom) {
            CorridorFading(walker: walker, depth: depth, opacity: YearsCorridor.captionOpacity) {
                YearsCorridorCaption(photo: photo, unit: stage.unit)
            }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(isLit ? 0.75 : 0.25), lineWidth: 1) }
        .background { shape.fill(.black).shadow(color: .black.opacity(0.55), radius: 25, y: 24) }
        .contentShape(shape)
        .onHover { inside in
            if inside { pointed = photo.index } else if pointed == photo.index { pointed = nil }
        }
        .onTapGesture {
            if photo.index == walker.rest {
                open()
            } else {
                walker.walk(in: corridor, to: photo.index, reduceMotion: reduceMotion)
            }
        }
        return CorridorHanging(walker: walker, depth: depth, stage: stage) { picture }
    }
}

/// A pan that only a trackpad or a mouse wheel makes.
private struct CorridorWheel: UIGestureRecognizerRepresentable {
    enum Phase { case moved, ended, cancelled }

    let update: (CGSize, Phase) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.allowedScrollTypesMask = .all
        pan.allowedTouchTypes = []
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let moved = pan.translation(in: pan.view)
        let translation = CGSize(width: moved.x, height: moved.y)
        switch pan.state {
        case .began, .changed: update(translation, .moved)
        case .ended: update(translation, .ended)
        case .cancelled, .failed: update(translation, .cancelled)
        default: break
        }
    }
}

// MARK: - Words

/// The year along the top of a hung photo, and a video's play badge. `unit` is `YearsCorridor.Stage.unit`.
struct YearsCorridorTopWords: View {
    let photo: YearsCorridorPhoto
    let unit: Double

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Text(verbatim: String(photo.year))
                .font(.system(size: 40 * unit, weight: .thin)).tracking(-1)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.6), radius: 5, y: 1)
                .padding(.leading, 18 * unit).padding(.top, 10 * unit)
            Spacer(minLength: 0)
            if photo.asset.isVideo { playBadge }
        }
    }

    private var playBadge: some View {
        Image(systemName: "play.fill")
            .font(.system(size: 14 * max(0.75, unit), weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 34 * max(0.75, unit), height: 34 * max(0.75, unit))
            .background(.black.opacity(0.5), in: Circle())
            .padding(14 * unit)
    }
}

/// How long ago, and when and where, along the bottom of a hung photo.
struct YearsCorridorCaption: View {
    let photo: YearsCorridorPhoto
    let unit: Double

    var body: some View {
        // iPad's photos are much larger, and their words grow with them.
        let largest = UIDevice.current.userInterfaceIdiom == .pad ? 1.4 : 1
        let text = max(0.75, min(largest, unit))
        VStack(alignment: .leading, spacing: 1) {
            Text(photo.ago).font(.system(size: 21 * text, weight: .bold)).lineLimit(1)
            Text(photo.detail).font(.system(size: 14 * text)).lineLimit(2)
        }
        .minimumScaleFactor(0.7)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18 * unit).padding(.bottom, 16 * unit).padding(.top, 50 * unit)
        .background(
            LinearGradient(
                colors: [.clear, Color(hex: 0x08060E).opacity(0.75)], startPoint: .top, endPoint: .bottom))
    }
}

// MARK: - Moving

/// One photo where you see it from where you are. Only this reads the position, so a walk draws no photo again.
private struct CorridorHanging<Picture: View>: View {
    let walker: YearsCorridorWalker
    let depth: Double
    let stage: YearsCorridor.Stage
    @ViewBuilder let picture: Picture

    var body: some View {
        picture.modifier(CorridorPlace(position: walker.position, depth: depth, stage: stage))
    }
}

/// Something on a photo that fades with how far away it is.
private struct CorridorFading<Content: View>: View {
    let walker: YearsCorridorWalker
    let depth: Double
    let opacity: (Double) -> Double
    @ViewBuilder let content: Content

    var body: some View {
        content.modifier(CorridorFade(position: walker.position, depth: depth, opacity: opacity))
    }
}

/// Puts a photo where it is seen from `position`. Animating the position walks along the perspective, not in a line.
private struct CorridorPlace: ViewModifier, Animatable {
    var position: Double
    let depth: Double
    let stage: YearsCorridor.Stage

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    func body(content: Content) -> some View {
        let ahead = depth - position
        let frame = stage.frame(ahead: ahead)
        let opacity = YearsCorridor.opacity(ahead)
        content
            .scaleEffect(YearsCorridor.scale(ahead), anchor: .topLeading)
            .offset(x: frame.minX, y: frame.minY)
            .opacity(opacity)
            .allowsHitTesting(opacity > 0.2)
    }
}

/// An opacity that follows how far away a year is.
private struct CorridorFade: ViewModifier, Animatable {
    var position: Double
    let depth: Double
    let opacity: (Double) -> Double

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    func body(content: Content) -> some View {
        content.opacity(opacity(depth - position))
    }
}
