import SwiftUI
import CoreLocation

// MARK: - The photo's other side

/// The back of the photo, like the back of a print or a postcard: the place is
/// a postmark over a map stamp, the date an inked stamp, the camera a lab
/// imprint, and the people and caption are written in by hand. Tap to turn it
/// back over.
struct PhotoBack: View {
    let asset: Asset
    let detail: AssetDTO?
    let faces: [FaceDTO]
    let ink: Color
    var cornerRadius: CGFloat = 26
    var onPerson: (String) -> Void
    var onTurnOver: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            shape.fill(.ultraThinMaterial)
            shape.fill(ink.opacity(0.07))
            if let cam = cameraName {
                LabWatermark(text: cam.uppercased()).clipShape(shape)
            }
            GeometryReader { g in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 22) {
                        HStack(alignment: .top, spacing: 12) {
                            message
                            Spacer(minLength: 0)
                            PostmarkedStamp(coordinate: coordinate, place: place, date: asset.localDate, ink: ink)
                        }
                        if !people.isEmpty { peopleRow }
                        Spacer(minLength: 0)
                        DateStamp(date: asset.localDate, ink: ink)
                        labImprint
                    }
                    .padding(22)
                    .frame(minHeight: g.size.height, alignment: .top)
                }
                .scrollBounceBehavior(.basedOnSize)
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

    /// The caption, or "Lisbon, on a Sunday evening".
    private var message: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let desc = detail?.exifInfo?.description, !desc.isEmpty {
                Text(desc)
            } else {
                Text([AssetText.place(asset, detail)?.components(separatedBy: ",").first, momentPhrase]
                    .compactMap { $0 }.joined(separator: ", "))
            }
        }
        .font(hand)
        .foregroundStyle(.white.opacity(0.92))
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 6)
    }

    /// "on a Sunday evening"
    private var momentPhrase: String {
        let h = LocalClock.hour(asset.localDate)
        let part = switch h {
        case 5..<12: "morning"
        case 12..<17: "afternoon"
        case 17..<21: "evening"
        default: "night"
        }
        return "on a \(LocalClock.string(asset.localDate, .weekdayLong)) \(part)"
    }

    private var peopleRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("with").font(hand).foregroundStyle(Tokens.textSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(people, id: \.id) { p in
                        Button { onPerson(p.id) } label: {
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
        .font(.system(size: 10, weight: .semibold, design: .monospaced))
        .tracking(1.2)
        .textCase(.uppercase)
        .foregroundStyle(Tokens.textTertiary)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1).offset(y: -8)
        }
    }

    private var imprintLines: [String] {
        let e = detail?.exifInfo
        var optics: [String] = []
        if let f = e?.focalLength, f > 0 { optics.append("\(f.formatted(.number.precision(.fractionLength(0...1)))) mm") }
        if let n = e?.fNumber, n > 0 { optics.append("ƒ\(n.formatted(.number.precision(.fractionLength(0...1))))") }
        if let t = e?.exposureTime, !t.isEmpty { optics.append(t.contains("/") || t.hasSuffix("s") ? t : "\(t)s") }
        if let iso = e?.iso { optics.append("ISO \(iso)") }
        var file: [String] = []
        if let name = detail?.originalFileName, !name.isEmpty { file.append(name) }
        if let w = e?.exifImageWidth ?? detail?.width, let h = e?.exifImageHeight ?? detail?.height { file.append("\(w) × \(h)") }
        if let b = e?.fileSizeInByte { file.append(ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .file)) }
        return [cameraName, optics.isEmpty ? nil : optics.joined(separator: " · "), file.isEmpty ? nil : file.joined(separator: " · ")]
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

// MARK: - Postmark over a map stamp

/// A perforated postage stamp showing the place on a map (or a plain glyph
/// without a location), cancelled by a round postmark with wavy lines.
private struct PostmarkedStamp: View {
    let coordinate: CLLocationCoordinate2D?
    let place: String?
    let date: Date
    let ink: Color

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            ZStack {
                PerforatedStamp().punched(Color.white.opacity(0.92))
                Group {
                    if let coordinate {
                        MiniMap(coordinate: coordinate, span: 0.08)
                    } else {
                        LinearGradient(colors: [ink.opacity(0.8), ink.opacity(0.35)], startPoint: .top, endPoint: .bottom)
                            .overlay(Image(systemName: "photo").font(.title2.weight(.semibold)).foregroundStyle(.white.opacity(0.85)))
                    }
                }
                .frame(width: 80, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 3))
            }
            .frame(width: 92, height: 108)
            .rotationEffect(.degrees(3))

            Postmark(place: place, date: date, ink: ink)
                .offset(x: -74, y: 44)
        }
        .padding(.trailing, 4)
        .padding(.bottom, 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(place.map { "Postmarked \($0)" } ?? "No location")
    }
}

/// A rectangle with semicircular notches along every edge.
nonisolated struct PerforatedStamp: Shape {
    var hole: CGFloat = 3.2
    var pitch: CGFloat = 10

    func path(in r: CGRect) -> Path {
        var p = Path(r)
        func holes(from a: CGPoint, to b: CGPoint) {
            let len = hypot(b.x - a.x, b.y - a.y)
            let n = max(1, Int(len / pitch))
            for i in 0...n {
                let t = CGFloat(i) / CGFloat(n)
                let c = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                p.addEllipse(in: CGRect(x: c.x - hole, y: c.y - hole, width: hole * 2, height: hole * 2))
            }
        }
        holes(from: CGPoint(x: r.minX, y: r.minY), to: CGPoint(x: r.maxX, y: r.minY))
        holes(from: CGPoint(x: r.minX, y: r.maxY), to: CGPoint(x: r.maxX, y: r.maxY))
        holes(from: CGPoint(x: r.minX, y: r.minY), to: CGPoint(x: r.minX, y: r.maxY))
        holes(from: CGPoint(x: r.maxX, y: r.minY), to: CGPoint(x: r.maxX, y: r.maxY))
        return p
    }

    /// Filled even-odd, so the holes punch through.
    func punched(_ c: Color) -> some View { fill(c, style: FillStyle(eoFill: true)) }
}

/// Round cancellation mark: city above, date across, country below, with wavy
/// lines trailing to the left.
private struct Postmark: View {
    let place: String?
    let date: Date
    let ink: Color

    var body: some View {
        let parts = (place ?? "").components(separatedBy: ", ")
        let city = parts.first.flatMap { $0.isEmpty ? nil : $0 } ?? "SpellBook"
        let country = parts.count > 1 ? parts.last! : LocalClock.string(date, .year)
        HStack(spacing: -6) {
            WavyLines().stroke(ink.opacity(0.75), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                .frame(width: 54, height: 34)
            ZStack {
                Circle().strokeBorder(ink.opacity(0.85), lineWidth: 2)
                Circle().strokeBorder(ink.opacity(0.6), lineWidth: 1).padding(5)
                VStack(spacing: 1) {
                    Text(city.uppercased()).font(.system(size: 8.5, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                    Text(LocalClock.string(date, .dayMonthYear).uppercased())
                        .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                        .padding(.vertical, 2)
                        .overlay(alignment: .top) { Rectangle().frame(height: 0.8) }
                        .overlay(alignment: .bottom) { Rectangle().frame(height: 0.8) }
                    Text(country.uppercased()).font(.system(size: 7, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                }
                .foregroundStyle(ink.opacity(0.9))
                .padding(.horizontal, 10)
            }
            .frame(width: 76, height: 76)
        }
        .rotationEffect(.degrees(-14))
        .blendMode(.plusLighter)
    }
}

private nonisolated struct WavyLines: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        for i in 0..<4 {
            let y = r.minY + r.height * (CGFloat(i) + 0.5) / 4
            p.move(to: CGPoint(x: r.minX, y: y))
            var x = r.minX
            while x < r.maxX {
                p.addQuadCurve(to: CGPoint(x: x + 6, y: y), control: CGPoint(x: x + 3, y: y - 3))
                p.addQuadCurve(to: CGPoint(x: x + 12, y: y), control: CGPoint(x: x + 9, y: y + 3))
                x += 12
            }
        }
        return p
    }
}

// MARK: - Date stamp

/// "SUN · 13 DEC 2026 · 20:08" inked in a slightly crooked box.
private struct DateStamp: View {
    let date: Date
    let ink: Color

    var body: some View {
        Text("\(LocalClock.string(date, .weekdayShort)) · \(LocalClock.string(date, .dayMonthYear)) · \(LocalClock.clock(date))".uppercased())
            .font(.system(size: 13, weight: .heavy, design: .monospaced))
            .tracking(1.5)
            .foregroundStyle(ink.opacity(0.9))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(ink.opacity(0.8), lineWidth: 2))
            .rotationEffect(.degrees(-2.5))
            .blendMode(.plusLighter)
            .accessibilityLabel(LocalClock.string(date, .full))
    }
}

// MARK: - Lab watermark

/// The camera's name repeated faintly on a slant, like the paper maker's
/// imprint on the back of an old print.
private struct LabWatermark: View {
    let text: String

    var body: some View {
        GeometryReader { g in
            let line = Array(repeating: text, count: 8).joined(separator: "   ·   ")
            VStack(alignment: .leading, spacing: 34) {
                ForEach(0..<14, id: \.self) { i in
                    Text(line).offset(x: CGFloat(i % 2) * -60)
                }
            }
            .font(.system(size: 10, weight: .heavy))
            .tracking(2)
            .foregroundStyle(Color.white.opacity(0.05))
            .fixedSize()
            .rotationEffect(.degrees(-24))
            .frame(width: g.size.width, height: g.size.height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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
                    .fill(RadialGradient(colors: [Color.white.opacity(0.05), Color.white.opacity(0.28)],
                                         center: .center, startRadius: 0, endRadius: max(1, radius)))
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
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .blendMode(.plusLighter)
        .position(x: rect.midX, y: rect.midY)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The silver left on a favorite's bottom-left corner.
struct SilverCorner: View {
    let rect: CGRect
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { ctx in
            let t = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate
            let sweep = Angle.degrees((t * 40).truncatingRemainder(dividingBy: 360))
            ZStack {
                Circle().fill(AngularGradient(colors: Silver.colors, center: .center, angle: sweep))
                Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 1)
            }
            .frame(width: 64, height: 64)
            .position(x: 0, y: rect.height)
        }
        .frame(width: rect.width, height: rect.height)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .white.opacity(0.4), radius: 4)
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
    static var gradient: LinearGradient { LinearGradient(colors: colors, startPoint: .bottomLeading, endPoint: .topTrailing) }
}
