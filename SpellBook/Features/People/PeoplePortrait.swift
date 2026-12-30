import SwiftUI

/// How the People page lays out the photo on its first screen.
nonisolated enum PeoplePortraitLayout: Equatable, Sendable {
    /// The photo fills the screen and the face lands in the same place every time: iPhone and narrow windows.
    case fill
    /// The whole photo, with the name under it.
    case above
    /// The whole photo, with the name to its left: wide windows.
    case beside

    static let radius: CGFloat = 18
    /// The room for the faces and the name to the left of the photo.
    static let columnWidth: CGFloat = 372

    static func layout(isPad: Bool, size: CGSize) -> Self {
        guard isPad, size.width >= 500 else { return .fill }
        return size.width >= 900 && size.width > size.height * 1.15 ? .beside : .above
    }

    /// Where the whole photo has to fit. `top` is the height of the status bar. Nil when the photo fills everything.
    func box(in size: CGSize, top: CGFloat) -> CGRect? {
        switch self {
        case .fill: return nil
        case .above:
            let y = top + 66
            return CGRect(x: 24, y: y, width: max(1, size.width - 48), height: max(1, size.height - y - 140))
        case .beside:
            let y = top + 6
            return CGRect(
                x: Self.columnWidth, y: y, width: max(1, size.width - Self.columnWidth - 24),
                height: max(1, size.height - y - 10))
        }
    }
}

struct PeoplePortrait<Controls: View>: View {
    let person: PersonInfo
    /// The caption's name: the person, or "Maya with Leo & Nana" while the page is filtered.
    let title: String
    let photo: PersonAsset
    let favorite: Bool
    let adjustable: Bool
    let flightAnchor: PhotoFlightAnchor
    let layout: PeoplePortraitLayout
    /// The height of the status bar, which the photo's space runs under.
    let top: CGFloat
    /// While the photos play, each is gone before a sharper copy would arrive.
    let sharpens: Bool
    let fade: Animation?
    let stop: () -> Void
    let open: () -> Void
    let step: (Int) -> Void
    @ViewBuilder let controls: () -> Controls
    @Environment(\.zoomNamespace) private var zoomNamespace
    @Environment(Router.self) private var router

    var body: some View {
        let isWhole = layout != .fill
        ZStack {
            if !isWhole { Color.black.zIndex(-1) }
            GeometryReader { geo in
                PeoplePortraitImage(
                    photo: photo, personID: person.id, flightAnchor: flightAnchor,
                    box: layout.box(in: geo.size, top: top), sharpens: sharpens, zoomNamespace: zoomNamespace
                )
            }
            // On its way from or to the Home tile.
            .opacity(router.tilePhotoAway == photo.id ? 0 : 1)
            .id(photo.id)
            .transition(.opacity)
        }
        .overlay(alignment: .top) {
            if !isWhole {
                LinearGradient(colors: [.black.opacity(0.65), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 150).allowsHitTesting(false)
            }
        }
        .clipped()
        .animation(fade, value: photo.id)
        .zoomSource(photo.id, isWhole ? nil : zoomNamespace)
        .contentShape(Rectangle())
        .onTapGesture { point in
            // Around a whole photo there is only its blur.
            if !isWhole || flightAnchor.pose?.frame.contains(point) != false { open() }
        }
        .gesture(
            DragGesture(minimumDistance: 16).onEnded { drag in
                let x = drag.translation.width
                if abs(x) > abs(drag.translation.height) { step(x < 0 ? 1 : -1) }
            }
        )
        .gesture(PeopleTouchDown(action: stop))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint(photo.asset.isImage ? "Opens the photo" : "Opens the video")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
        .modifier(PortraitAdjustment(enabled: adjustable, step: step))
        .overlay(alignment: layout == .beside ? .bottomLeading : .bottom) {
            if layout == .beside { column } else { caption }
        }
        .background { PhotoFlightAnchorView(anchor: flightAnchor) }
        .onChange(of: isWhole, initial: true) {
            flightAnchor.cornerRadius = $1 ? PeoplePortraitLayout.radius : 0
        }
    }

    private var detail: some View {
        Text(PeopleCaption.line(date: photo.asset.localDate, favorite: favorite, today: SpellDeckView.today()))
            .font(.subheadline.weight(.medium)).foregroundStyle(Tokens.textSecondary)
            .lineLimit(1).minimumScaleFactor(0.75)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// The year, the name and the switches to the left of the photo.
    private var column: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: String(LocalClock.year(photo.asset.localDate))).titleStyle(40)
                Text(title).titleStyle(84, lines: 3)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            detail.padding(.top, 4)
            VStack(alignment: .leading, spacing: 4) { controls() }
                .padding(.top, 14)
        }
        .photoTextShadow()
        .frame(width: PeoplePortraitLayout.columnWidth - 48, alignment: .leading)
        .padding(.leading, 32)
        .padding(.bottom, 10)
    }

    private var caption: some View {
        let date = photo.asset.localDate
        let year = LocalClock.year(date)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).titleStyle(54)
                Spacer(minLength: 0)
                Text(verbatim: String(year)).titleStyle(44).fixedSize()
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            if layout == .fill && GalleryWallOption.isAvailable {
                // A narrow iPad window has two switches, which leave no room beside them.
                detail
                HStack(spacing: 8) { controls() }.frame(minHeight: Tokens.tapTarget)
            } else {
                HStack(spacing: 8) {
                    detail
                    Spacer(minLength: 0)
                    controls()
                }
                .frame(minHeight: Tokens.tapTarget)
            }
        }
        .padding(.horizontal, layout == .fill ? 16 : 24)
        .padding(.top, layout == .fill ? 56 : 0)
        .padding(.bottom, 8)
        .background {
            if layout == .fill {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black.opacity(0.72), location: 0.53),
                        .init(color: .black.opacity(0.95), location: 1),
                    ], startPoint: .top, endPoint: .bottom
                )
                .allowsHitTesting(false)
            }
        }
    }

    private var accessibilityLabel: String {
        let date = LocalClock.string(photo.asset.localDate, .monthLongYear)
        return "\(title), \(date)" + (favorite ? ", favorite" : "")
    }
}

/// Behind a whole photo: a soft, dark copy of it that fills the page.
struct PeopleBackdrop: View {
    let photo: PersonAsset
    let fade: Animation?

    var body: some View {
        ZStack {
            Color.black.zIndex(-1)
            if let hash = photo.asset.thumbhash, let soft = Thumbhash.image(base64: hash) {
                Color.clear
                    .overlay {
                        Image(uiImage: soft).resizable().interpolation(.high).scaledToFill()
                            .scaleEffect(1.2)
                            .blur(radius: 40)
                    }
                    .clipped()
                    .overlay(.black.opacity(0.5))
                    .id(photo.id)
                    .transition(.opacity)
            }
        }
        .animation(fade, value: photo.id)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The line under the name. The year is already large beside the name, so it only names the month.
nonisolated enum PeopleCaption {
    static func line(date: Date, favorite: Bool, today: Date) -> String {
        let years = LocalClock.year(today) - LocalClock.year(date)
        let relative = years == 1 ? "1 year ago" : years > 1 ? "\(years) years ago" : nil
        return [LocalClock.string(date, .monthLong), relative, favorite ? "favorite" : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

private struct PortraitAdjustment: ViewModifier {
    let enabled: Bool
    let step: (Int) -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: step(1)
                case .decrement: step(-1)
                @unknown default: break
                }
            }
        } else {
            content
        }
    }
}

/// Reports contact even when a swipe or the surrounding scroll view claims the gesture.
struct PeopleTouchDown: UIGestureRecognizerRepresentable {
    let action: () -> Void

    func makeUIGestureRecognizer(context: Context) -> TouchDown {
        let recognizer = TouchDown()
        recognizer.cancelsTouchesInView = false
        recognizer.action = action
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: TouchDown, context: Context) {
        recognizer.action = action
    }

    final class TouchDown: UIGestureRecognizer {
        var action: (() -> Void)?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            action?()
            state = .failed
        }
    }
}

/// A person's photo filling its frame, placed so their face sits at the same spot every time. With a `box`, the whole
/// photo inside that instead.
struct PeoplePortraitImage: View {
    let photo: PersonAsset
    let personID: String
    var faceWidth: CGFloat?
    var faceLine: CGFloat = 0.38
    /// Kept up to date with how the photo is placed, for its flight to All photos.
    var flightAnchor: PhotoFlightAnchor?
    var box: CGRect?
    /// Loads the full-size photo where the preview would be stretched.
    var sharpens = false
    /// For opening a whole photo in the Viewer; one that fills its frame leaves that to the page.
    var zoomNamespace: Namespace.ID?
    @Environment(Session.self) private var session
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: UIImage?
    @State private var sharp: UIImage?
    @State private var eyes: CGPoint?
    @State private var detectedFace: CGRect?
    /// How far down the People over time tile has its faces.
    static let tileFaceLine: CGFloat = 0.42
    /// Faces found on the device for photos the server has no face box for yet, so revisits place them at once.
    private static var detectedFaces: [String: CGRect] = [:]
    private static var knownEyes: [String: CGPoint] = [:]

    init(
        photo: PersonAsset, personID: String, faceWidth: CGFloat? = nil, faceLine: CGFloat = 0.38,
        flightAnchor: PhotoFlightAnchor? = nil, box: CGRect? = nil, sharpens: Bool = false,
        zoomNamespace: Namespace.ID? = nil
    ) {
        self.photo = photo
        self.flightAnchor = flightAnchor
        self.personID = personID
        self.faceWidth = faceWidth
        self.faceLine = faceLine
        self.box = box
        self.sharpens = sharpens
        self.zoomNamespace = zoomNamespace
    }

    var body: some View {
        let preview = image ?? session.pipeline.cached(photo.id, .preview)
        let current = sharp ?? preview ?? session.pipeline.cached(photo.id, .thumbnail)
        let face = photo.faceBox ?? detectedFace ?? Self.detectedFaces[photo.id]
        let seenEyes = eyes ?? Self.knownEyes[photo.id]
        GeometryReader { geo in
            if let current {
                let frame =
                    box.map { PeoplePortraitPlacement.whole(image: current.size, in: $0) }
                    ?? PeoplePortraitPlacement.frame(
                        image: current.size, viewport: geo.size, face: face, eyes: seenEyes,
                        faceWidth: faceWidth, faceLine: faceLine)
                let wanted = preview.flatMap { preview in
                    sharpens && photo.asset.isImage
                        ? PeoplePortraitPlacement.sharperPixels(
                            preview: preview.pixels, frame: frame.size, scale: displayScale) : nil
                }
                placed(Image(uiImage: current).resizable().interpolation(.high), in: frame)
                    .task(id: wanted) { if let wanted { await sharpen(to: wanted) } }
                    .onChange(
                        of: PhotoFlightPose(
                            assetID: photo.id, image: current, frame: frame, opening: box == nil ? nil : frame),
                        initial: true
                    ) {
                        flightAnchor?.pose = $1
                        // In the tile's opening the face goes where the tile has its own.
                        let size = current.size
                        flightAnchor?.fit = {
                            PeoplePortraitPlacement.frame(
                                image: size, viewport: $0, face: face, eyes: seenEyes, faceWidth: $0.width * 0.6,
                                faceLine: Self.tileFaceLine)
                        }
                    }
            } else if let hash = photo.asset.thumbhash, let placeholder = Thumbhash.image(base64: hash) {
                if let box {
                    let size = CGSize(width: photo.asset.ratio, height: 1)
                    placed(
                        Image(uiImage: placeholder).resizable(),
                        in: PeoplePortraitPlacement.whole(image: size, in: box))
                } else {
                    Image(uiImage: placeholder).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            } else {
                PeoplePortraitLoading(personID: personID)
            }
        }
        .clipped()
        .task(id: photo.faceBox) {
            guard let preview = try? await session.pipeline.image(photo.id, .preview), !Task.isCancelled else { return }
            image = preview
            guard photo.asset.isImage else { return }
            var box = photo.faceBox ?? Self.detectedFaces[photo.id]
            if box == nil, let found = await FaceAligner.largestFace(in: preview) {
                guard !Task.isCancelled else { return }
                Self.detectedFaces[photo.id] = found
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { detectedFace = found }
                box = found
            }
            guard let box else { return }
            let center = await FaceAligner.eyeCenter(in: preview, face: box)
            guard !Task.isCancelled else { return }
            Self.knownEyes[photo.id] = center
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { eyes = center }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func placed(_ image: Image, in frame: CGRect) -> some View {
        if box == nil {
            image.frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
        } else {
            image.frame(width: frame.width, height: frame.height)
                .clipShape(RoundedRectangle(cornerRadius: PeoplePortraitLayout.radius, style: .continuous))
                .zoomSource(photo.id, zoomNamespace)
                .shadow(color: .black.opacity(0.45), radius: 28, y: 14)
                .position(x: frame.midX, y: frame.midY)
        }
    }

    /// The preview shows first. A photo that is only passed on the ruler never gets here.
    private func sharpen(to pixels: Int) async {
        do {
            try await Task.sleep(for: .milliseconds(350))
            let full = try await session.pipeline.image(photo.id, .fullsize, maxPixel: pixels)
            try Task.checkCancellation()
            sharp = full
        } catch {
            // Canceled, or it couldn't be loaded: the preview stays.
        }
    }
}

struct PeoplePortraitLoading: View {
    let personID: String
    var name: String? = nil
    @Environment(Session.self) private var session
    @State private var image: UIImage?

    init(person: PersonInfo) {
        personID = person.id
        name = person.displayName
    }

    init(personID: String) { self.personID = personID }

    var body: some View {
        Color.black.overlay {
            if let thumbnail = image ?? session.pipeline.cachedPerson(personID) {
                Image(uiImage: thumbnail).resizable().scaledToFill()
                    .blur(radius: 30)
                    .scaleEffect(1.12)
                    .overlay(.black.opacity(0.26))
            }
        }
        .clipped()
        .task(id: personID) {
            image = nil
            let result = try? await session.pipeline.personThumbnail(personID)
            guard !Task.isCancelled else { return }
            image = result
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name.map { "Loading photos of \($0)" } ?? "Loading photo")
    }
}

/// Computes a full-bleed crop and clamps its translation to the image edges.
nonisolated enum PeoplePortraitPlacement {
    /// The whole image, as large as fits in the middle of `box`.
    static func whole(image: CGSize, in box: CGRect) -> CGRect {
        guard image.width > 0, image.height > 0 else { return .zero }
        let scale = min(box.width / image.width, box.height / image.height)
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        return CGRect(
            x: box.midX - size.width / 2, y: box.midY - size.height / 2, width: size.width, height: size.height)
    }

    /// The longest side to load the full-size photo at when the preview would be visibly stretched, else nil. In steps,
    /// so that a small change of place doesn't load it again, and with a limit for memory.
    static func sharperPixels(preview: CGSize, frame: CGSize, scale: CGFloat) -> Int? {
        let shown = max(frame.width, frame.height) * scale
        guard shown > max(preview.width, preview.height) * 1.2 else { return nil }
        return min(3200, Int((shown / 400).rounded(.up)) * 400)
    }

    /// `faceWidth`: how wide the face should be (default a third of the viewport); `faceLine`: how far down its
    /// center sits.
    static func frame(
        image: CGSize, viewport: CGSize, face: CGRect?, eyes: CGPoint?,
        faceWidth: CGFloat? = nil, faceLine: CGFloat = 0.38
    ) -> CGRect {
        guard image.width > 0, image.height > 0, viewport.width > 0, viewport.height > 0 else { return .zero }
        let fill = max(viewport.width / image.width, viewport.height / image.height)
        let bounds = CGRect(origin: .zero, size: CGSize(width: 1, height: 1))
        let box = face?.intersection(bounds)
        let usable = box.flatMap { !$0.isEmpty ? $0 : nil }
        let faceScale = usable.map { (faceWidth ?? viewport.width / 3) / ($0.width * image.width) } ?? fill
        let scale = max(fill, faceScale)
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        // With no face found, faces in people photos are usually in the upper third: put that at the face line
        // rather than the middle, which in a wide frame shows only a tall photo's neck and chest.
        let anchor = usable.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: 0.5, y: 1.0 / 3)
        let refined = usable.flatMap { box in eyes.flatMap { box.contains($0) ? $0 : nil } }
        let targetY = viewport.height * faceLine
        // Align detected eyes to the point just above the intended face center.
        let eyeOffset = refined == nil ? 0 : (usable?.height ?? 0) * size.height * 0.08
        let x = viewport.width / 2 - (refined?.x ?? anchor.x) * size.width
        let y = targetY - eyeOffset - (refined?.y ?? anchor.y) * size.height
        return CGRect(
            x: min(0, max(viewport.width - size.width, x)),
            y: min(0, max(viewport.height - size.height, y)),
            width: size.width, height: size.height)
    }
}

extension UIImage {
    fileprivate var pixels: CGSize { CGSize(width: size.width * scale, height: size.height * scale) }
}
