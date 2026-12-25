import SwiftUI

/// Where you are in the corridor. Only the views that move with you read `position`, so a swipe doesn't redraw the
/// page around the corridor.
@Observable final class YearsCorridorWalker {
    private(set) var position = 0.0
    /// The year you are at, or walking to.
    private(set) var rest = 0
    /// The year you last arrived at: the sharp photos and the covers follow this one.
    private(set) var settled = 0
    @ObservationIgnored private(set) var dragStart: Int?

    func stand(in corridor: YearsCorridor, at index: Int) {
        dragStart = nil
        rest = corridor.clamped(index)
        settled = rest
        position = corridor.depth(rest)
    }

    func walk(in corridor: YearsCorridor, to index: Int, reduceMotion: Bool) {
        dragStart = nil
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
        withAnimation(.timingCurve(0.33, 1, 0.68, 1, duration: duration)) {
            position = depth
        } completion: { [self] in
            if rest == target { settled = target }
        }
    }

    func drag(in corridor: YearsCorridor, by translation: CGSize, reduceMotion: Bool) {
        let start = dragStart ?? rest
        dragStart = start
        guard !reduceMotion else { return }
        // A short spring, so that taking hold during a walk doesn't jump.
        withAnimation(.interactiveSpring(response: 0.15, dampingFraction: 1)) {
            position = corridor.position(dragging: translation, from: start)
        }
    }

    func release(in corridor: YearsCorridor, by translation: CGSize, reduceMotion: Bool) {
        walk(
            in: corridor, to: corridor.index(releasing: translation, from: dragStart ?? rest),
            reduceMotion: reduceMotion)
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
    let isSharp: Bool
    var id: Int { year }
}

/// The floor and the photos. Walking only moves, scales and fades what is already there.
struct YearsCorridorScene: View {
    let corridor: YearsCorridor
    let stage: YearsCorridor.Stage
    let walker: YearsCorridorWalker
    let photos: [YearsCorridorPhoto]
    /// The photo in front was tapped.
    let open: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var isDragging = false

    /// A drag that starts at the left edge is the system's swipe back.
    private static let edge = 24.0

    var body: some View {
        ZStack(alignment: .topLeading) {
            floor
            ForEach(photos) { photo in
                hung(photo)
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
        .onChange(of: isDragging) {
            // The system can take a drag away without ending it.
            if !isDragging, walker.dragStart != nil {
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

    private var floor: some View {
        ForEach(Array(corridor.floor.enumerated()), id: \.offset) { _, line in
            VStack(spacing: 0) {
                Rectangle().fill(.white.opacity(0.4)).frame(height: 1.5)
                Text(verbatim: line.label)
                    .font(.system(size: 13 * max(0.75, stage.unit), weight: .semibold)).monospacedDigit()
                    .foregroundStyle(line.hasPhotos ? Color(hex: 0xFFD9A0) : .white.opacity(0.62))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(width: 378 * stage.unit)
            .modifier(
                CorridorFloorPlace(
                    position: walker.position, depth: line.depth, corridor: corridor, stage: stage,
                    width: 378 * stage.unit))
        }
        .zIndex(-1000)
        .allowsHitTesting(false)
    }

    private func hung(_ photo: YearsCorridorPhoto) -> some View {
        let size = stage.photo
        let shape = RoundedRectangle(cornerRadius: 22 * stage.unit, style: .continuous)
        let depth = corridor.depths[photo.index]
        return AssetImage(
            id: photo.asset.id, thumbhash: photo.asset.thumbhash, size: photo.isSharp ? .preview : .thumbnail,
            progressive: true
        )
        .frame(width: size.width, height: size.height)
        .overlay {
            Color(hex: 0x0A0C1A)
                .modifier(
                    CorridorFade(position: walker.position, depth: depth, opacity: YearsCorridor.darkness))
        }
        .overlay(alignment: .topLeading) { yearLabel(photo) }
        .overlay(alignment: .topTrailing) {
            if photo.asset.isVideo { playBadge }
        }
        .overlay(alignment: .bottom) {
            caption(photo)
                .modifier(
                    CorridorFade(position: walker.position, depth: depth, opacity: YearsCorridor.captionOpacity))
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.25), lineWidth: 1) }
        .background { shape.fill(.black).shadow(color: .black.opacity(0.55), radius: 25, y: 24) }
        .contentShape(shape)
        .onTapGesture {
            if photo.index == walker.rest {
                open()
            } else {
                walker.walk(in: corridor, to: photo.index, reduceMotion: reduceMotion)
            }
        }
        .modifier(CorridorPlace(position: walker.position, index: photo.index, corridor: corridor, stage: stage))
    }

    private func yearLabel(_ photo: YearsCorridorPhoto) -> some View {
        Text(verbatim: String(photo.year))
            .font(.system(size: 40 * stage.unit, weight: .thin)).tracking(-1)
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.6), radius: 5, y: 1)
            .padding(.leading, 18 * stage.unit).padding(.top, 10 * stage.unit)
    }

    private func caption(_ photo: YearsCorridorPhoto) -> some View {
        let unit = max(0.75, min(1, stage.unit))
        return VStack(alignment: .leading, spacing: 1) {
            Text(photo.ago).font(.system(size: 21 * unit, weight: .bold)).lineLimit(1)
            Text(photo.detail).font(.system(size: 14 * unit)).lineLimit(2)
        }
        .minimumScaleFactor(0.7)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18 * stage.unit).padding(.bottom, 16 * stage.unit).padding(.top, 50 * stage.unit)
        .background(
            LinearGradient(
                colors: [.clear, Color(hex: 0x08060E).opacity(0.75)], startPoint: .top, endPoint: .bottom))
    }

    private var playBadge: some View {
        Image(systemName: "play.fill")
            .font(.system(size: 14 * max(0.75, stage.unit), weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 34 * max(0.75, stage.unit), height: 34 * max(0.75, stage.unit))
            .background(.black.opacity(0.5), in: Circle())
            .padding(14 * stage.unit)
    }
}

// MARK: - Moving

/// Puts a photo where it is seen from `position`. Animating the position walks along the perspective, not in a line.
private struct CorridorPlace: ViewModifier, Animatable {
    var position: Double
    let index: Int
    let corridor: YearsCorridor
    let stage: YearsCorridor.Stage

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    func body(content: Content) -> some View {
        let ahead = corridor.depths[index] - position
        let frame = stage.frame(side: YearsCorridor.side(index), standing: corridor.side(at: position), ahead: ahead)
        let opacity = YearsCorridor.opacity(ahead)
        content
            .scaleEffect(YearsCorridor.scale(ahead), anchor: .topLeading)
            .offset(x: frame.minX, y: frame.minY)
            .opacity(opacity)
            .allowsHitTesting(opacity > 0.2)
    }
}

private struct CorridorFloorPlace: ViewModifier, Animatable {
    var position: Double
    let depth: Double
    let corridor: YearsCorridor
    let stage: YearsCorridor.Stage
    let width: Double

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    func body(content: Content) -> some View {
        let ahead = depth - position
        let point = stage.floorPoint(standing: corridor.side(at: position), ahead: ahead)
        content
            .scaleEffect(YearsCorridor.scale(ahead), anchor: .top)
            .offset(x: point.x - width / 2, y: point.y)
            .opacity(YearsCorridor.floorOpacity(ahead))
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
