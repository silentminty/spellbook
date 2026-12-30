import SwiftUI
import CoreLocation

// MARK: - The photo's other side

/// The back of the photo, like a passport page: a map of where it was taken
/// across the top with an entry stamp (place and date), then the people and
/// description written in, then the camera as a lab imprint, all over the photo
/// blurred and mirrored as if seen through the paper. Nothing repeats the top
/// bar. Tap or swipe down to turn it back over.
struct PhotoBack: View {
    let asset: Asset
    let detail: AssetDTO?
    let faces: [FaceDTO]
    let ink: Color
    var cornerRadius: CGFloat = ViewerRoom.photoRadius
    /// A wide card has the map at the start and the words beside it.
    var sideBySide = false
    var onPerson: (String) -> Void
    var onTurnOver: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            // The photo itself, blurred and mirrored, as if seen through the paper.
            Color.black
            AssetImage(id: asset.id, thumbhash: asset.thumbhash, size: .preview)
                .scaleEffect(x: -1.25, y: 1.25)
                .blur(radius: 36)
                .saturation(1.2)
                .opacity(0.9)
            Color.black.opacity(0.32)
            GeometryReader { g in
                // Nothing to write in (no people, no description): the map takes the space.
                let written = description != nil || !people.isEmpty
                let beside = sideBySide && written
                let layout =
                    beside
                    ? AnyLayout(HStackLayout(alignment: .top, spacing: 0))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                layout {
                    MapHeader(
                        coordinate: coordinate, place: place, date: asset.localDate, stampInside: beside || !written
                    )
                    .frame(width: beside ? g.size.width / 2 : nil)
                    .frame(height: written && !beside ? max(170, g.size.height * 0.46) : nil)
                    .frame(maxHeight: written && !beside ? nil : .infinity)
                    .zIndex(1)
                    VStack(alignment: .leading, spacing: 14) {
                        if let description { note(description) }
                        if !people.isEmpty { peopleRow }
                        if written { Spacer(minLength: 0) }
                        labImprint
                    }
                    .padding(.horizontal, beside ? 28 : 22)
                    .padding(.top, beside ? 28 : written ? 18 : 14)
                    .padding(.bottom, beside ? 24 : 20)
                }
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 30, y: 18)
        .contentShape(shape)
        .onTapGesture(perform: onTurnOver)
        .accessibilityAction(named: "Turn over", onTurnOver)
    }

    // MARK: Handwriting

    private var hand: Font { .system(.title3, design: .serif).italic().weight(.medium) }

    private var description: String? {
        detail?.exifInfo?.description.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The photo's description, handwritten.
    private func note(_ text: String) -> some View {
        Text(text)
            .font(hand)
            .foregroundStyle(.white.opacity(0.92))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6)
    }

    private var peopleRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("with").font(hand).foregroundStyle(Tokens.textSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(people, id: \.id) { p in
                        Button {
                            onPerson(p.id)
                        } label: {
                            VStack(spacing: 4) {
                                PersonAvatar(personId: p.id, size: 46)
                                    .overlay(Circle().strokeBorder(.white.opacity(0.5), lineWidth: 1.5))
                                Text(p.name.isEmpty ? "someone" : p.name)
                                    .font(.system(.subheadline, design: .serif).italic())
                                    .foregroundStyle(.white).lineLimit(1)
                            }
                            .frame(minWidth: 56)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(p.name.isEmpty ? "Unnamed person" : p.name), see over time")
                    }
                }
            }
        }
    }

    // MARK: Lab imprint

    private var labImprint: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(imprintLines, id: \.self) { Text($0) }
        }
        .font(.system(size: 14, weight: .medium, design: .monospaced))
        .tracking(0.4)
        .lineSpacing(4)
        .textCase(.uppercase)
        .foregroundStyle(.white.opacity(0.8))
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1).offset(y: -8)
        }
    }

    private var imprintLines: [String] {
        if asset.isOnlyOnPhone { return ["Not uploaded yet"] }
        let e = detail?.exifInfo
        var optics: [String] = []
        if let f = e?.focalLength, f > 0 {
            optics.append("\(f.formatted(.number.precision(.fractionLength(0...1)))) mm")
        }
        if let n = e?.fNumber, n > 0 { optics.append("ƒ\(n.formatted(.number.precision(.fractionLength(0...1))))") }
        if let t = e?.exposureTime, !t.isEmpty { optics.append(t.contains("/") || t.hasSuffix("s") ? t : "\(t)s") }
        if let iso = e?.iso { optics.append("ISO \(iso)") }
        var file: [String] = []
        if let name = detail?.originalFileName, !name.isEmpty { file.append(name) }
        if let w = e?.exifImageWidth ?? detail?.width, let h = e?.exifImageHeight ?? detail?.height {
            file.append("\(w) × \(h)")
        }
        if let b = e?.fileSizeInByte {
            file.append(ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .file))
        }
        return [
            cameraName, optics.isEmpty ? nil : optics.joined(separator: " · "),
            file.isEmpty ? nil : file.joined(separator: " · "),
        ]
        .compactMap { $0 }
    }

    // MARK: Data

    private var cameraName: String? {
        guard let e = detail?.exifInfo else { return nil }
        let s = [e.make, e.model].compactMap { $0 }.joined(separator: " ")
        if let m = e.model, let make = e.make, m.hasPrefix(make) { return m }
        return s.isEmpty ? nil : s
    }

    private var place: String? { AssetText.place(asset, detail) }

    private var coordinate: CLLocationCoordinate2D? {
        if let lat = detail?.exifInfo?.latitude, let lon = detail?.exifInfo?.longitude, lat != 0 || lon != 0 {
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        return asset.coordinate
    }

    private var people: [PersonDTO] {
        var seen = Set<String>()
        var out: [PersonDTO] = []
        for p in (detail?.people ?? []) + faces.compactMap(\.person) where !seen.contains(p.id) {
            seen.insert(p.id); out.append(p)
        }
        return out
    }
}

// MARK: - Map with an entry stamp

/// The top of the back: a map of where the photo was taken, fading into the
/// card, with a round entry stamp (place and date) on its lower-right edge.
/// Without a location there is no map, only the stamp.
private struct MapHeader: View {
    let coordinate: CLLocationCoordinate2D?
    let place: String?
    let date: Date
    /// The stamp sits inside the map's corner (when the map fills the card)
    /// rather than straddling its lower edge.
    var stampInside = false
    /// The map is made a moment after the card starts turning, so building it
    /// doesn't stutter the turn; it fades in while the back comes round.
    @State private var showMap = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let coordinate {
                Group {
                    if showMap {
                        MiniMap(coordinate: coordinate, span: 0.02)
                            .transition(.opacity)
                    } else {
                        Color.black.opacity(0.25)
                    }
                }
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 70)
                }
                .task {
                    try? await Task.sleep(for: .milliseconds(220))
                    withAnimation(.easeOut(duration: 0.3)) { showMap = true }
                }
                Postmark(place: place, date: date)
                    .padding(.trailing, 16)
                    .padding(.bottom, stampInside ? 18 : 0)
                    .offset(y: stampInside ? 0 : 40)
            } else {
                Postmark(place: place, date: date)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            place.map { "Taken in \($0), \(LocalClock.string(date, .dayMonthYear))" }
                ?? LocalClock.string(date, .dayMonthYear))
    }
}

/// Round entry stamp: city above, date across, country below, in warm ink on
/// a dark disc so it reads over the map or any photo.
private struct Postmark: View {
    let place: String?
    let date: Date

    static let ink = Color(hex: 0xFFD38A)

    var body: some View {
        let parts = (place ?? "").components(separatedBy: ", ")
        let city = parts.first.flatMap { $0.isEmpty ? nil : $0 } ?? "SpellBook"
        let country = parts.count > 1 ? parts.last! : LocalClock.string(date, .year)
        let ink = Self.ink
        ZStack {
            Circle().fill(Color.black.opacity(0.72))
            Circle().strokeBorder(ink, lineWidth: 2.5)
            Circle().strokeBorder(ink.opacity(0.7), lineWidth: 1.2).padding(6)
            VStack(spacing: 4) {
                Text(city.uppercased()).font(.system(size: 12, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.7)
                Text(LocalClock.string(date, .dayMonthYear).uppercased())
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.vertical, 3)
                    .overlay(alignment: .top) { Rectangle().frame(height: 1.2) }
                    .overlay(alignment: .bottom) { Rectangle().frame(height: 1.2) }
                Text(country.uppercased()).font(.system(size: 11, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(ink)
            .padding(.horizontal, 14)
        }
        .frame(width: 124, height: 124)
        .shadow(color: .black.opacity(0.4), radius: 6, y: 2)
        .rotationEffect(.degrees(-10))
    }
}

// MARK: - Flip

/// Turns the photo over: the card moves from the photo's rectangle to the
/// back's while spinning on its vertical axis. Each face is laid out at its own
/// final size and scaled, so nothing reflows mid-turn. Reduce Motion crossfades.
struct FlipCard<Front: View, Back: View>: View, Animatable {
    var progress: Double
    let from: CGRect
    let to: CGRect
    let flat: Bool
    @ViewBuilder var front: Front
    @ViewBuilder var back: Back

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let r = from.interpolated(to: to, t: CGFloat(progress))
        let showBack = progress >= 0.5
        ZStack {
            front
                .frame(width: from.width, height: from.height)
                .scaleEffect(x: r.width / max(1, from.width), y: r.height / max(1, from.height))
                .opacity(flat ? 1 - progress : (showBack ? 0 : 1))
            back
                .frame(width: to.width, height: to.height)
                .scaleEffect(x: r.width / max(1, to.width), y: r.height / max(1, to.height))
                .rotation3DEffect(.degrees(flat ? 0 : 180), axis: (x: 0, y: 1, z: 0))
                .opacity(flat ? progress : (showBack ? 1 : 0))
                .allowsHitTesting(progress > 0.99)
        }
        .frame(width: r.width, height: r.height)
        .rotation3DEffect(.degrees(flat ? 0 : progress * 180), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
        .position(x: r.midX, y: r.midY)
    }
}

// MARK: - Silvering (favorite)

/// Favoriting silvers the photo: a wave of mirror-silver blooms from the corner
/// nearest the heart and leaves a small silver corner behind. Unfavoriting
/// runs it backwards, into the heart.
struct SilverBloom: View, Animatable {
    var progress: Double
    let rect: CGRect
    let flat: Bool

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let origin = CGPoint(x: rect.minX, y: rect.maxY)
        let reach = hypot(rect.width, rect.height) * 1.1
        let radius = reach * progress
        let fade = 1 - progress
        ZStack {
            if flat {
                Silver.gradient.opacity(0.35 * sin(progress * .pi))
            } else {
                // The silvered area behind the wave.
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color.white.opacity(0.05), Color.white.opacity(0.28)],
                            center: .center, startRadius: 0, endRadius: max(1, radius))
                    )
                    .frame(width: radius * 2, height: radius * 2)
                    .position(x: origin.x - rect.minX, y: origin.y - rect.minY)
                    .opacity(fade)
                // The wave front.
                Circle()
                    .strokeBorder(Silver.angular, lineWidth: 18 + 40 * fade)
                    .frame(width: radius * 2 + 30, height: radius * 2 + 30)
                    .position(x: origin.x - rect.minX, y: origin.y - rect.minY)
                    .blur(radius: 6)
                    .opacity(fade)
            }
        }
        .frame(width: rect.width, height: rect.height)
        .clipShape(RoundedRectangle(cornerRadius: ViewerRoom.photoRadius, style: .continuous))
        .blendMode(.plusLighter)
        .position(x: rect.midX, y: rect.midY)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

enum Silver {
    static let colors: [Color] = [
        Color(white: 0.98), Color(white: 0.62), Color(white: 0.95), Color(white: 0.5),
        Color(white: 0.9), Color(white: 0.7), Color(white: 0.98),
    ]
    static var angular: AngularGradient { AngularGradient(colors: colors, center: .center) }
    static var gradient: LinearGradient {
        LinearGradient(colors: colors, startPoint: .bottomLeading, endPoint: .topTrailing)
    }
}

// MARK: - Swipe down on the back

/// While the back shows, a vertical pan on the card turns it back over. It is a
/// UIKit pan on the window that every other gesture must wait for, so the
/// system's swipe-down-to-close (from the zoom transition) can't take the
/// swipe and close the viewer instead. The view itself takes no touches; its
/// bounds only mark where a swipe may start.
struct BackSwipeCatcher: UIViewRepresentable {
    var onChange: (CGFloat) -> Void
    var onEnd: (_ translation: CGFloat, _ velocity: CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> CatcherView {
        let v = CatcherView()
        v.isUserInteractionEnabled = false
        v.coordinator = context.coordinator
        context.coordinator.area = v
        return v
    }

    func updateUIView(_ v: CatcherView, context: Context) {
        context.coordinator.onChange = onChange
        context.coordinator.onEnd = onEnd
    }

    static func dismantleUIView(_ v: CatcherView, coordinator: Coordinator) { coordinator.detach() }

    final class CatcherView: UIView {
        weak var coordinator: Coordinator?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let w = window { coordinator?.attach(to: w) } else { coordinator?.detach() }
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onChange: (CGFloat) -> Void = { _ in }
        var onEnd: (CGFloat, CGFloat) -> Void = { _, _ in }
        weak var area: UIView?
        private var pan: UIPanGestureRecognizer?

        func attach(to window: UIWindow) {
            guard pan == nil else { return }
            let p = UIPanGestureRecognizer(target: self, action: #selector(handle(_:)))
            p.delegate = self
            window.addGestureRecognizer(p)
            pan = p
        }

        func detach() {
            if let p = pan { p.view?.removeGestureRecognizer(p) }
            pan = nil
        }

        @objc private func handle(_ p: UIPanGestureRecognizer) {
            let dy = p.translation(in: p.view).y
            switch p.state {
            case .changed: onChange(dy)
            case .ended, .cancelled: onEnd(dy, p.velocity(in: p.view).y)
            default: break
            }
        }

        /// Only a mostly-downward swipe that starts on the card.
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let p = g as? UIPanGestureRecognizer, let area else { return false }
            guard area.bounds.contains(p.location(in: area)) else { return false }
            let v = p.velocity(in: area)
            return v.y > 0 && v.y > abs(v.x)
        }

        /// Every other gesture (the system's swipe-to-close included) waits for this one to fail.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}
