import SwiftUI

struct PeoplePortrait: View {
    let person: PersonInfo
    let photo: PersonAsset
    let favorite: Bool
    let adjustable: Bool
    let fade: Animation?
    let stop: () -> Void
    let open: () -> Void
    let step: (Int) -> Void
    let showHalo: (Bool) -> Void
    @Environment(\.zoomNamespace) private var zoomNamespace

    var body: some View {
        ZStack {
            Color.black.zIndex(-1)
            PeoplePortraitImage(photo: photo, personID: person.id)
                .id(photo.id)
                .transition(.opacity)
        }
        .overlay(alignment: .bottom) { caption.allowsHitTesting(false) }
        .overlay(alignment: .top) {
            LinearGradient(colors: [.black.opacity(0.65), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 150).allowsHitTesting(false)
        }
        .clipped()
        .animation(fade, value: photo.id)
        .zoomSource(photo.id, zoomNamespace)
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .gesture(DragGesture(minimumDistance: 16).onEnded { drag in
            let x = drag.translation.width
            let y = drag.translation.height
            if abs(x) > abs(y) {
                step(x < 0 ? 1 : -1)
            } else {
                showHalo(y < 0)
            }
        })
        .gesture(PeopleTouchDown(action: stop))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint(photo.asset.isImage ? "Opens the photo" : "Opens the video")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
        .modifier(PortraitAdjustment(enabled: adjustable, step: step))
    }

    private var caption: some View {
        let date = photo.asset.localDate
        let year = LocalClock.year(date)
        let years = LocalClock.year(SpellDeckView.today()) - year
        let relative = years == 0 ? "this year" : years == 1 ? "1 year ago" : years > 1 ? "\(years) years ago" : nil
        let subtitle = [LocalClock.string(date, .monthYear), relative, favorite ? "favorite" : nil]
            .compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(person.displayName).titleStyle(54)
                Spacer(minLength: 0)
                Text(verbatim: String(year)).titleStyle(44).fixedSize()
            }
            Text(subtitle).font(.subheadline.weight(.medium)).foregroundStyle(Tokens.textSecondary)
        }
        .padding(.horizontal, 16)
        .padding(.top, 56)
        .padding(.bottom, 17)
        .background {
            LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black.opacity(0.72), location: 0.53),
                .init(color: .black.opacity(0.95), location: 1)
            ], startPoint: .top, endPoint: .bottom)
        }
    }

    private var accessibilityLabel: String {
        let date = LocalClock.string(photo.asset.localDate, .monthLongYear)
        return "\(person.displayName), \(date)" + (favorite ? ", favorite" : "")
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

private struct PeoplePortraitImage: View {
    let photo: PersonAsset
    let personID: String
    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: UIImage?
    @State private var eyes: CGPoint?

    var body: some View {
        let current = image ?? session.pipeline.cached(photo.id, .preview)
            ?? session.pipeline.cached(photo.id, .thumbnail)
        GeometryReader { geo in
            if let current {
                let frame = PeoplePortraitPlacement.frame(image: current.size, viewport: geo.size, face: photo.faceBox, eyes: eyes)
                Image(uiImage: current).resizable().interpolation(.high)
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
            } else if let hash = photo.asset.thumbhash, let placeholder = Thumbhash.image(base64: hash) {
                Image(uiImage: placeholder).resizable().scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
            } else {
                PeoplePortraitLoading(personID: personID)
            }
        }
        .clipped()
        .task {
            if let preview = try? await session.pipeline.image(photo.id, .preview), !Task.isCancelled {
                image = preview
                if let box = photo.faceBox, photo.asset.isImage {
                    let center = await FaceAligner.eyeCenter(in: preview, face: box)
                    guard !Task.isCancelled else { return }
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { eyes = center }
                }
            }
        }
        .accessibilityHidden(true)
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
    static func frame(image: CGSize, viewport: CGSize, face: CGRect?, eyes: CGPoint?) -> CGRect {
        guard image.width > 0, image.height > 0, viewport.width > 0, viewport.height > 0 else { return .zero }
        let fill = max(viewport.width / image.width, viewport.height / image.height)
        let bounds = CGRect(origin: .zero, size: CGSize(width: 1, height: 1))
        let box = face?.intersection(bounds)
        let usable = box.flatMap { !$0.isEmpty ? $0 : nil }
        let faceScale = usable.map { viewport.width / (3 * $0.width * image.width) } ?? fill
        let scale = max(fill, faceScale)
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        let anchor = usable.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: 0.5, y: 0.5)
        let refined = usable.flatMap { box in eyes.flatMap { box.contains($0) ? $0 : nil } }
        let targetY = usable == nil ? viewport.height * 0.5 : viewport.height * 0.38
        // Align detected eyes to the point just above the intended face center.
        let eyeOffset = refined == nil ? 0 : (usable?.height ?? 0) * size.height * 0.08
        let x = viewport.width / 2 - (refined?.x ?? anchor.x) * size.width
        let y = targetY - eyeOffset - (refined?.y ?? anchor.y) * size.height
        return CGRect(x: min(0, max(viewport.width - size.width, x)),
                      y: min(0, max(viewport.height - size.height, y)),
                      width: size.width, height: size.height)
    }
}
