import SwiftUI
import UIKit

/// Measured from the top of the full-bleed photo. Leave room for the dock and
/// home indicator even in a short window.
struct DaydreamLayout {
    let size: CGSize
    let inset: EdgeInsets
    let horizon: CGFloat
    let photoHeight: CGFloat
    var width: CGFloat { size.width }
    /// The path leaves room for the whole sun at both ends.
    var arcWidth: CGFloat { min(620, max(1, width - inset.leading - inset.trailing - 48)) }
    var left: CGFloat { (width - arcWidth) / 2 }
    /// The time and place start with the sun's path on a wide screen, near the edge on a narrow one.
    var textLeft: CGFloat { arcWidth == 620 ? left : inset.leading + 22 }
    var sunRadius: CGFloat { 21 }
    var compact: Bool { size.height < 520 }
    var captionY: CGFloat { horizon - (compact ? 121 : 144) }
    var clockY: CGFloat { captionY + (compact ? 25 : 40) }
    /// How much of the photo's bottom melts into the sky.
    var melt: CGFloat { max(0, min(250, photoHeight * 0.41)) }
    var stride: CGFloat { width * 4 / 3 }

    init(_ geometry: GeometryProxy) {
        inset = geometry.safeAreaInsets
        size = CGSize(
            width: geometry.size.width + inset.leading + inset.trailing,
            height: geometry.size.height + inset.top + inset.bottom)
        horizon = size.height - inset.bottom - 118
        photoHeight = horizon - 82
    }
}

/// Where a photo goes. `behind` is for its blurred copy, when the photo itself doesn't fill the screen.
struct DaydreamPlacement {
    let photo: CGRect
    var behind: CGRect?
}

extension DaydreamLayout {
    /// The middle of the sun, or the moon, on its path.
    func sun(at minute: Double) -> CGPoint {
        let time = max(300, minute)
        return CGPoint(
            x: left + arcWidth * DaydreamTrack.fraction(time), y: horizon - DaydreamTrack.altitude(time))
    }

    /// `offset` is how far the photo is from its resting place while it moves.
    func place(_ picture: DaydreamPlayer.Picture, offset: CGFloat = 0) -> DaydreamPlacement {
        let size = picture.image.size
        // A little extra image on the moving edge covers the entire melt. At rest
        // even a wide group gets the full viewport for its faces.
        let overhang = min(abs(offset) / 3, width / 3)
        let left = offset > 0 ? -overhang : 0
        let right = offset < 0 ? width + overhang : width
        let fill = max((width + overhang) / size.width, photoHeight / size.height)
        // Choose the part for the photo at rest, so nothing jumps while it moves.
        let rest = max(width / size.width, photoHeight / size.height)
        let visible = CGSize(width: width / (size.width * rest), height: photoHeight / (size.height * rest))
        let zoom = picture.backdrop == nil ? 1 : DaydreamFraming.zoom(for: picture.faces, visible: visible)
        guard zoom < 0.999 else {
            let w = size.width * fill, h = size.height * fill
            let focus = DaydreamFraming.focus(on: picture.faces, visible: visible)
            let x = width / 2 - (focus?.x ?? 0.5) * w
            let y = focus.map { photoHeight * 0.4 - $0.y * h } ?? (photoHeight - h) / 2
            return DaydreamPlacement(
                photo: CGRect(
                    x: offset + max(right - w, min(left, x)),
                    y: max(photoHeight - h, min(0, y)), width: w, height: h))
        }
        // The picked people stand too far apart to fill the screen. The photo gets as small as they need.
        let behind = CGSize(width: size.width * fill, height: size.height * fill)
        // Wide enough for the melt while it moves, like a photo that fills the screen.
        let coversWidth = size.width * rest * zoom >= width - 0.5
        let scale = coversWidth ? max(rest * zoom, (width + overhang) / size.width) : rest * zoom
        let w = size.width * scale, h = size.height * scale
        let shown = CGSize(width: min(1, visible.width / zoom), height: min(1, visible.height / zoom))
        let focus = DaydreamFraming.focus(on: picture.faces, visible: shown) ?? CGPoint(x: 0.5, y: 0.5)
        let x = coversWidth ? max(right - w, min(left, width / 2 - focus.x * w)) : (width - w) / 2
        let free = photoHeight - h
        let y = free > 0 ? free * 0.45 : max(free, min(0, photoHeight * 0.4 - focus.y * h))
        return DaydreamPlacement(
            photo: CGRect(x: offset + x, y: y, width: w, height: h),
            behind: CGRect(
                x: offset + (width - behind.width) / 2, y: (photoHeight - behind.height) / 2,
                width: behind.width, height: behind.height))
    }
}

struct DaydreamCanvas: View {
    let layout: DaydreamLayout
    let player: DaydreamPlayer
    let photos: [Asset]
    let reduced: Bool
    /// The photo on its way from or to the Home tile.
    let away: String?
    @Environment(Session.self) private var session
    @State private var placeholders: [String: DaydreamPlayer.Picture] = [:]

    var body: some View {
        let position = player.position
        let pictures = player.available
        let fallback = placeholders
        let track = player.track
        let minute = track.minute(at: position)
        let marker = reduced ? Double(track.minutes[player.index]) : minute
        Canvas { context, size in
            let sky = DaydreamTrack.sky(minute: Int(minute.rounded()))
            let top = Color(hex: sky.bottom)
            let bottom = Color(hex: sky.top)
            let bounds = CGRect(origin: .zero, size: size)
            let fade = layout.photoHeight - layout.melt
            let base = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [top, bottom]),
                startPoint: CGPoint(x: 0, y: fade), endPoint: CGPoint(x: 0, y: size.height))
            context.fill(Path(bounds), with: base)
            context.fill(Path(bounds), with: .color(.black.opacity(0.58)))

            let first = Int(position)
            let progress = position - Double(first)
            var layer = context
            layer.clip(to: Path(CGRect(x: 0, y: 0, width: size.width, height: layout.photoHeight)))
            layer.clipToLayer { mask in
                mask.fill(
                    Path(bounds),
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: .white, location: 0), .init(color: .white.opacity(0.28), location: 0.68),
                            .init(color: .clear, location: 1),
                        ]),
                        startPoint: CGPoint(x: 0, y: fade), endPoint: CGPoint(x: 0, y: layout.photoHeight - 8)))
            }
            for i in first...min(first + 1, photos.count - 1) {
                guard photos[i].id != away, let picture = pictures[photos[i].id] ?? fallback[photos[i].id] else {
                    continue
                }
                var panel = layer
                let offset = reduced ? 0 : (Double(i) - position) * layout.stride
                if i != first {
                    if reduced {
                        panel.opacity = progress
                    } else {
                        let x = offset - layout.width / 3
                        panel.clipToLayer { mask in
                            mask.fill(
                                Path(bounds),
                                with: .linearGradient(
                                    Gradient(colors: [.clear, .white]),
                                    startPoint: CGPoint(x: x, y: 0), endPoint: CGPoint(x: offset, y: 0)))
                        }
                    }
                }
                draw(picture, offset: offset, in: &panel)
            }
            context.fill(
                Path(bounds),
                with: .linearGradient(
                    Gradient(colors: [.black.opacity(0.58), .clear]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: layout.inset.top + 105)))
            drawHorizon(track, minute: marker, in: &context)
            drawClock(Int(minute.rounded()), in: &context)
        }
        .accessibilityHidden(true)
        .onChange(of: Int(position), initial: true) { _, left in
            // Scrubbing and backward swipes can expose a photo before its preview arrives.
            // Use only local pixels until the player requests that photo.
            var pair: [String: DaydreamPlayer.Picture] = [:]
            for photo in photos[left...].prefix(2) where player.picture(of: photo.id) == nil {
                if let image = session.pipeline.bestCached(photo.id)
                    ?? photo.thumbhash.flatMap({ Thumbhash.image(base64: $0) })
                {
                    pair[photo.id] = .init(image: image, faces: [])
                }
            }
            placeholders = pair
        }
    }

    private func draw(_ picture: DaydreamPlayer.Picture, offset: CGFloat, in context: inout GraphicsContext) {
        let place = layout.place(picture, offset: offset)
        var photo = context
        if let behind = place.behind, let backdrop = picture.backdrop {
            // The photo's soft edges melt into the blurred copy behind it.
            context.draw(Image(uiImage: backdrop), in: behind)
            let rect = place.photo
            if rect.height < layout.photoHeight {
                feather(rect, from: CGPoint(x: 0, y: rect.minY), to: CGPoint(x: 0, y: rect.maxY), in: &photo)
            }
            if rect.width < layout.width - 0.5 {
                feather(rect, from: CGPoint(x: rect.minX, y: 0), to: CGPoint(x: rect.maxX, y: 0), in: &photo)
            }
        }
        photo.draw(Image(uiImage: picture.image), in: place.photo)
    }

    private func feather(_ rect: CGRect, from start: CGPoint, to end: CGPoint, in context: inout GraphicsContext) {
        context.clipToLayer { mask in
            mask.fill(
                Path(rect),
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: .clear, location: 0), .init(color: .white, location: 0.13),
                        .init(color: .white, location: 0.87), .init(color: .clear, location: 1),
                    ]),
                    startPoint: start, endPoint: end))
        }
    }

    private func drawClock(_ minute: Int, in context: inout GraphicsContext) {
        let fontSize: CGFloat = layout.compact ? 40 : 60
        let time = Text(DaydreamTrack.time(minute)).font(.system(size: fontSize, weight: .ultraLight)).monospacedDigit()
        let suffix = Text(minute < 720 ? " am" : " pm").font(.system(size: 24, weight: .light))
        let clock = context.resolve(Text("\(time)\(suffix)").foregroundStyle(.white))
        let width = clock.measure(in: layout.size).width
        context.scaleBy(x: min(1, (layout.width - layout.textLeft - layout.inset.trailing - 22) / max(1, width)), y: 1)
        context.draw(clock, at: CGPoint(x: layout.textLeft, y: layout.clockY), anchor: .leading)
    }

    private func drawHorizon(_ track: DaydreamTrack, minute: Double, in context: inout GraphicsContext) {
        var line = Path()
        line.move(to: CGPoint(x: layout.left, y: layout.horizon))
        line.addLine(to: CGPoint(x: layout.left + layout.arcWidth, y: layout.horizon))
        context.stroke(line, with: .color(.white.opacity(0.3)), lineWidth: 1)
        var arc = Path()
        arc.move(to: layout.sun(at: 300))
        for t in stride(from: 310, through: 1440, by: 10) { arc.addLine(to: layout.sun(at: Double(t))) }
        context.stroke(arc, with: .color(.white.opacity(0.55)), lineWidth: 1.5)
        func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
        }
        for time in track.minutes { context.fill(circle(layout.sun(at: Double(time)), 3.5), with: .color(.white)) }
        let center = layout.sun(at: minute)
        let radius = layout.sunRadius
        let sun = minute >= 390 && minute < 1110
        let glow = sun ? Color(hex: 0xFFD678, opacity: 0.75) : Color(hex: 0xBECDFF, opacity: 0.45)
        let colors = sun ? [Color(hex: 0xFFFBE8), Color(hex: 0xFFD36B)] : [.white, Color(hex: 0xC9D2EA)]
        context.fill(
            circle(center, radius + 35),
            with: .radialGradient(
                Gradient(colors: [glow, .clear]),
                center: center, startRadius: 0, endRadius: radius + 35))
        context.fill(
            circle(center, radius),
            with: .radialGradient(
                Gradient(colors: colors),
                center: CGPoint(x: center.x - 5, y: center.y - 5), startRadius: 0, endRadius: radius + 5))
        // The sun is the Play button, and so is the moon.
        guard photos.count > 1 else { return }
        let symbol = Text(Image(systemName: player.playing ? "pause.fill" : "play.fill"))
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Color(hex: sun ? 0x4A3208 : 0x1C2440))
        context.draw(symbol, at: CGPoint(x: center.x + (player.playing ? 0 : 1), y: center.y))
    }
}
