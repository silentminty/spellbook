import SwiftUI

/// Spin as a slide projector with its round tray and the photo Spin is on as a slide sticking up from it. Awake,
/// the lamp comes on, the tray turns and the beam throws the photo onto the bare table. Drawn on a 230 × 170 sheet.
///
/// Like the Bento tile, which isn't built while the table is, the projector moves on to a new day once after
/// the app is opened again, when it first comes into view.
struct TableProjector: View {
    /// The photo Spin is on, with its color. Nil before the first photo.
    let slide: TableSubjects.Slide?
    let size: CGSize
    let wake: TableWake
    /// Home is on top, the app is active and nothing covers it.
    let onTop: Bool
    /// True while the new day is being picked: the page opened then does the spin itself.
    @Binding var picking: Bool

    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Environment(\.stationaryTable) private var stationary
    @State private var inViewport = false
    private var visible: Bool { stationary || inViewport }
    /// The slide's picture and the faces in it.
    @State private var picture: (id: String, image: UIImage)?
    @State private var faces: (id: String, boxes: [CGRect])?

    private var store: SpinStore { session.spin }
    private var shouldMoveOn: Bool { visible && onTop && store.tileOpening != nil && store.current != nil }

    var body: some View {
        ZStack(alignment: .topLeading) {
            TableSpotShadow(opacity: wake.isOpen ? 0.6 : 0.5).onSheet(46, 132, 190, 50)
            beam
            thrown
            lens
            housing
            TableTurning(moves: wake.moves) { seconds in
                tray.rotationEffect(.degrees(TableArt.trayAngle(seconds: seconds)))
            }
            .onSheet(79, 22, 124, 124)
            standing
            Circle().fill(Color(hex: 0xE8683C)).onSheet(73, 133, 10, 10)
        }
        .tableSheet(230, 170, in: size)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: picture?.id)
        .task(id: slide?.id) { await load() }
        .onScrollVisibilityChange(threshold: 0.4) { inViewport = $0 }
        .onChange(of: shouldMoveOn, initial: true) {
            guard shouldMoveOn, let opening = store.tileOpening else { return }
            store.tileOpening = nil
            // At launch the first day is already on the projector.
            guard opening == .newDay else { return }
            picking = true
            Task {
                await store.spin()
                picking = false
            }
        }
    }

    // MARK: The photo

    /// The slide and the thrown photo show one picture, as large as the larger of them.
    private func load() async {
        guard let slide else {
            picture = nil
            return
        }
        guard picture?.id != slide.id else { return }
        let pixels = Int((Self.throwSide * 1.5 * min(size.width / 230, size.height / 170) * displayScale).rounded(.up))
        // As `AssetImage`: a failed load is tried again, or the slide would stay blank.
        for delay in [0, 500, 2000] {
            if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
            guard !Task.isCancelled else { return }
            guard let image = try? await session.pipeline.image(slide.id, .preview, maxPixel: pixels) else { continue }
            let boxes = await FaceAligner.largestFace(in: image).map { [$0] } ?? []
            guard !Task.isCancelled else { return }
            faces = (slide.id, boxes)
            picture = (slide.id, image)
            return
        }
    }

    /// The photo filling a window of `size`, on its face if it has one. Until it is there, its color.
    private func photo(_ size: CGSize) -> some View {
        ZStack {
            slide?.color ?? Color(hex: 0xE8883C)
            if let picture {
                let crop = TableWindow.crop(
                    ratio: picture.image.size.width / max(1, picture.image.size.height), in: size,
                    faces: faces?.id == picture.id ? faces?.boxes ?? [] : [])
                Image(uiImage: picture.image).resizable()
                    .frame(width: crop.width, height: crop.height)
                    .position(x: crop.midX, y: crop.midY)
                    .id(picture.id)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    /// The white-framed slide in the tray's near slot, always in view. Its foot is down in the tray.
    private var standing: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 5).fill(Color(hex: 0xF7F3EA)).onSheet(0, 0, 78, 68)
            photo(CGSize(width: 64, height: 48)).clipShape(RoundedRectangle(cornerRadius: 2)).onSheet(7, 7, 64, 48)
            // The slot's edge in front of it.
            Capsule().fill(Color(hex: 0x15171D)).onSheet(-3, 63, 84, 8)
        }
        .frame(width: 78, height: 68, alignment: .topLeading)
        .background(alignment: .bottom) { TableSpotShadow(opacity: 0.5).frame(width: 100, height: 34).offset(y: 12) }
        .rotationEffect(.degrees(-3))
        .onSheet(102, -20, 78, 68)
    }

    /// How large the photo is on the table.
    private static let throwSide: CGFloat = 132

    /// The photo in the beam, on the bare table: soft at its edges and warm from the lamp.
    private var thrown: some View {
        let side = Self.throwSide
        let edge: [Gradient.Stop] = [
            .init(color: .clear, location: 0), .init(color: .black, location: 0.09),
            .init(color: .black, location: 0.91), .init(color: .clear, location: 1),
        ]
        return photo(CGSize(width: side, height: side))
            .overlay(Color(hex: 0xFFE2AE).opacity(0.14))
            .mask(LinearGradient(stops: edge, startPoint: .leading, endPoint: .trailing))
            .mask(LinearGradient(stops: edge, startPoint: .top, endPoint: .bottom))
            .opacity(wake.isOpen && slide != nil ? 0.94 : 0)
            .animation(reduceMotion ? nil : .easeInOut(duration: wake.isOpen ? 0.27 : 0.35), value: wake.isOpen)
            .onSheet(-140, 25, side, side)
            .allowsHitTesting(false)
    }

    /// The lamp's light, a drawn cone from the lens over the photo it throws.
    private var beam: some View {
        Path { path in
            path.move(to: CGPoint(x: 40, y: 78))
            path.addLine(to: CGPoint(x: -152, y: 11))
            path.addLine(to: CGPoint(x: -152, y: 171))
            path.addLine(to: CGPoint(x: 40, y: 104))
            path.closeSubpath()
        }
        // The path's box runs from -152 to 40 of this 230 point wide frame.
        .fill(
            LinearGradient(
                colors: [Color(hex: 0xFFE9BE, opacity: 0.8), Color(hex: 0xFFE9BE, opacity: 0)],
                startPoint: UnitPoint(x: 40.0 / 230, y: 0.5), endPoint: UnitPoint(x: -152.0 / 230, y: 0.5))
        )
        .frame(width: 230, height: 170)
        .opacity(wake.isOpen ? 1 : 0)
        .animation(reduceMotion ? nil : .easeInOut(duration: wake.isOpen ? 0.27 : 0.35), value: wake.isOpen)
        .allowsHitTesting(false)
    }

    private var lens: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0x5A5E6C)).onSheet(34, 70, 30, 42)
            RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0x8D92A3)).onSheet(28, 66, 14, 50)
        }
    }

    private var housing: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 24).fill(Color(hex: 0x6F7484)).onSheet(58, 18, 166, 142)
            RoundedRectangle(cornerRadius: 24).fill(Color(hex: 0xC6C9D2)).onSheet(58, 14, 166, 140)
        }
    }

    /// The tray seen from above, drawn around its own center.
    private var tray: some View {
        ZStack {
            Circle().fill(Color(hex: 0x23252E))
            // The slides in their slots, and the one in the photo's color.
            Circle().stroke(Color(hex: 0xF2EADB), style: StrokeStyle(lineWidth: 16, dash: [3.2, 4.81]))
                .frame(width: 102, height: 102)
            Circle().trim(from: 0, to: 3.2 / (.pi * 102)).stroke(slide?.color ?? Color(hex: 0xE8883C), lineWidth: 16)
                .frame(width: 102, height: 102)
                .rotationEffect(.degrees(-90))
            Circle().fill(Color(hex: 0x353846)).frame(width: 68, height: 68)
            Capsule().fill(Color(hex: 0x8D92A3)).frame(width: 4, height: 32).offset(y: -14)
            Circle().fill(Color(hex: 0x8D92A3)).frame(width: 18, height: 18)
        }
        .frame(width: 124, height: 124)
    }
}
