import SwiftUI
import UIKit

/// The palette that tints blobs and the accent ("glow"). Set from the photo in
/// focus: newest photo on Home, the open photo in the Viewer.
@Observable final class Ambient {
    var colors: [Color] = Ambient.fallback
    var accent: Color = Tokens.fallbackAccent
    private(set) var sourceKey: String?

    static let fallback: [Color] = [Color(hex: 0xFF8A4C), Color(hex: 0x6B4CFF), Color(hex: 0x1FA2A8)]

    func focus(thumbhash: String?, key: String) {
        guard key != sourceKey else { return }
        sourceKey = key
        guard let thumbhash, let rgba = Thumbhash.decode(base64: thumbhash) else { return }
        apply(Palette.extract(rgba))
    }

    func focus(image: UIImage, key: String) {
        guard key != sourceKey else { return }
        sourceKey = key
        guard let rgba = Palette.downsample(image) else { return }
        apply(Palette.extract(rgba))
    }

    func reset() {
        sourceKey = nil
        apply(Palette.Result(colors: Ambient.fallback, accent: Tokens.fallbackAccent))
    }

    private func apply(_ p: Palette.Result) {
        withAnimation(.easeInOut(duration: 1.2)) {
            colors = p.colors
            accent = p.accent
        }
    }
}

nonisolated enum Palette {
    struct Result { let colors: [Color]; let accent: Color }

    /// Mean HSB saturation below which a photo counts as grey.
    static let greyThreshold = 0.14

    /// Palettes for grey photos: dusk, lagoon, ember, orchid, aurora.
    static let muted: [[UInt32]] = [
        [0xFF8A4C, 0x6B4CFF, 0xFF4C9A],
        [0x2FD4C4, 0x3D6BFF, 0x8C4CFF],
        [0xFFB547, 0xFF5A3D, 0xB23DFF],
        [0xE05CFF, 0x5C7CFF, 0xFF6FA8],
        [0x4CFF9A, 0x2FA8FF, 0x7A4CFF],
    ]

    nonisolated(unsafe) private static let greyCache = NSCache<NSString, NSNumber>()

    /// How grey a photo is, from its thumbhash: 1 = fully grey, 0 = colorful. Cached.
    static func greyness(thumbhash: String?) -> Double {
        thumbhash.flatMap { greynessIfDecodable(thumbhash: $0) } ?? 0
    }

    /// Shares the greyness cache, preserving missing scores for callers that rank photos.
    static func greynessIfDecodable(thumbhash: String) -> Double? {
        let key = thumbhash as NSString
        if let n = greyCache.object(forKey: key) {
            return n.doubleValue >= 0 ? n.doubleValue : nil
        }
        guard let rgba = Thumbhash.decode(base64: thumbhash) else {
            greyCache.setObject(NSNumber(value: -1), forKey: key)
            return nil
        }
        let px = rgba.pixels
        var sum = 0.0, n = 0.0, i = 0
        while i + 3 < px.count {
            let r = Double(px[i]), g = Double(px[i + 1]), b = Double(px[i + 2])
            let mx = max(r, g, b), mn = min(r, g, b)
            sum += mx > 0 ? (mx - mn) / mx : 0
            n += 1; i += 4
        }
        let sat = n > 0 ? sum / n : 0
        let score = min(1, max(0, (greyThreshold + 0.08 - sat) / 0.12))
        greyCache.setObject(NSNumber(value: score), forKey: key)
        return score
    }

    /// 2–3 color palette from a 32×32 thumbhash decode or a 16×16 downsample.
    static func extract(_ rgba: Thumbhash.RGBA) -> Result {
        let px = rgba.pixels
        let buckets = hueBuckets(px)
        // Near-grey photos (screenshots, documents, snow) would give a dull grey
        // glow: use a curated palette instead, picked from the pixels so
        // neighboring screenshots don't all look alike.
        let pixelCount = Double(max(1, px.count / 4))
        let meanSat = buckets.values.reduce(0) { $0 + $1.sat } / pixelCount
        if meanSat < greyThreshold {
            let seed = px.reduce(0) { ($0 &+ Int($1)) & 0xFFFF }
            let p = muted[seed % muted.count]
            return Result(colors: p.map { Color(hex: $0) }, accent: Color(hex: p[0]))
        }
        let ranked = buckets.values.sorted { $0.n > $1.n }
        var colors: [UIColor] = ranked.prefix(3).map {
            UIColor(red: $0.r / $0.n, green: $0.g / $0.n, blue: $0.b / $0.n, alpha: 1)
        }
        if colors.isEmpty {
            return Result(
                colors: [Color(hex: 0xFF8A4C), Color(hex: 0x6B4CFF), Color(hex: 0x1FA2A8)], accent: Color(hex: 0xFF8A4C)
            )
        }
        while colors.count < 3 { colors.append(colors[colors.count - 1].shifted(hue: 0.08)) }
        let boosted = colors.map { $0.boosted(minSaturation: 0.45, brightness: 0.85) }
        // Accent: the most saturated of the boosted colors, lifted for contrast on near-black.
        let accent = boosted.max { $0.saturation < $1.saturation }!.boosted(minSaturation: 0.6, brightness: 1.0)
        return Result(colors: boosted.map { Color(uiColor: $0) }, accent: Color(uiColor: accent))
    }

    /// The photo's three dominant colors in 0xRRGGBB, without glow adjustments.
    static func photoColors(_ rgba: Thumbhash.RGBA) -> [UInt32] {
        let ranked = hueBuckets(rgba.pixels).sorted {
            $0.value.n != $1.value.n ? $0.value.n > $1.value.n : $0.key < $1.key
        }
        func byte(_ channel: Double) -> UInt32 { UInt32(min(255, max(0, (channel * 255).rounded()))) }
        var colors = ranked.prefix(3).map { _, e in
            byte(e.r / e.n) << 16 | byte(e.g / e.n) << 8 | byte(e.b / e.n)
        }
        guard let last = colors.last else { return [] }
        while colors.count < 3 { colors.append(last) }
        return colors
    }

    private typealias HueBucket = (r: Double, g: Double, b: Double, n: Double, sat: Double)

    private static func hueBuckets(_ pixels: [UInt8]) -> [Int: HueBucket] {
        var buckets: [Int: HueBucket] = [:]
        var i = 0
        while i + 3 < pixels.count {
            let r = Double(pixels[i]) / 255, g = Double(pixels[i + 1]) / 255, b = Double(pixels[i + 2]) / 255
            let ui = UIColor(red: r, green: g, blue: b, alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
            ui.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
            let key = Int(h * 12) % 12
            var e = buckets[key] ?? (0, 0, 0, 0, 0)
            let w = 0.25 + Double(s) * Double(v)  // favor vivid pixels
            e.r += r * w; e.g += g * w; e.b += b * w; e.n += w; e.sat += Double(s)
            buckets[key] = e
            i += 4
        }
        return buckets
    }

    static func downsample(_ image: UIImage, side: Int = 16) -> Thumbhash.RGBA? {
        guard let cg = image.cgImage else { return nil }
        var px = [UInt8](repeating: 0, count: side * side * 4)
        let ok: Bool = px.withUnsafeMutableBytes { buf in
            guard
                let ctx = CGContext(
                    data: buf.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return ok ? Thumbhash.RGBA(width: side, height: side, pixels: px) : nil
    }
}

private extension UIColor {
    nonisolated var saturation: CGFloat {
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        return s
    }
    nonisolated func boosted(minSaturation: CGFloat, brightness: CGFloat) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        return UIColor(
            hue: h, saturation: max(s, minSaturation), brightness: min(1, max(v, brightness * 0.8)), alpha: 1)
    }
    nonisolated func shifted(hue delta: CGFloat) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        return UIColor(hue: (h + delta).truncatingRemainder(dividingBy: 1), saturation: s, brightness: v, alpha: 1)
    }
}

/// Near-black ground with 2–3 large blurred blobs drifting on 14–22 s loops. They stand still where `motionRests` is set.
struct AmbientBackground: View {
    @Environment(Ambient.self) private var ambient
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var intensity: Double = 1

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                LinearGradient(colors: [Tokens.ground, Tokens.groundWarm], startPoint: .top, endPoint: .bottom)
                RestingTimeline(minimumInterval: 1.0 / 20, paused: reduceMotion) { time in
                    let t = reduceMotion ? 0 : time
                    ZStack {
                        blob(
                            ambient.colors[safe: 0] ?? Tokens.fallbackAccent, size: w * 1.0, opacity: 0.62,
                            x: w * (0.25 + 0.12 * sin(t * 2 * .pi / 18)), y: h * (0.18 + 0.06 * cos(t * 2 * .pi / 18)))
                        blob(
                            ambient.colors[safe: 1] ?? .purple, size: w * 0.9, opacity: 0.5,
                            x: w * (0.8 + 0.1 * cos(t * 2 * .pi / 22)), y: h * (0.45 + 0.08 * sin(t * 2 * .pi / 22)))
                        blob(
                            ambient.colors[safe: 2] ?? .teal, size: w * 0.8, opacity: 0.45,
                            x: w * (0.35 + 0.14 * sin(t * 2 * .pi / 14 + 1)),
                            y: h * (0.85 + 0.05 * cos(t * 2 * .pi / 14)))
                    }
                }
                .blur(radius: 80)
                .opacity(intensity)
                // Keep text contrast: a dark veil over the blobs.
                Color.black.opacity(0.28)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func blob(_ color: Color, size: CGFloat, opacity: Double, x: CGFloat, y: CGFloat) -> some View {
        Circle().fill(color.opacity(opacity)).frame(width: size, height: size).position(x: x, y: y)
    }
}

extension Array {
    nonisolated subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
