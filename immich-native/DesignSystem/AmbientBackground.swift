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

    /// 2–3 colour palette from a 32×32 thumbhash decode or a 16×16 downsample.
    static func extract(_ rgba: Thumbhash.RGBA) -> Result {
        var buckets: [Int: (r: Double, g: Double, b: Double, n: Double, sat: Double)] = [:]
        let px = rgba.pixels
        var i = 0
        while i + 3 < px.count {
            let r = Double(px[i]) / 255, g = Double(px[i + 1]) / 255, b = Double(px[i + 2]) / 255
            let ui = UIColor(red: r, green: g, blue: b, alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
            ui.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
            let key = Int(h * 12) % 12
            var e = buckets[key] ?? (0, 0, 0, 0, 0)
            let w = 0.25 + Double(s) * Double(v)   // favour vivid pixels
            e.r += r * w; e.g += g * w; e.b += b * w; e.n += w; e.sat += Double(s)
            buckets[key] = e
            i += 4
        }
        let ranked = buckets.values.sorted { $0.n > $1.n }
        var colors: [UIColor] = ranked.prefix(3).map {
            UIColor(red: $0.r / $0.n, green: $0.g / $0.n, blue: $0.b / $0.n, alpha: 1)
        }
        if colors.isEmpty { return Result(colors: [Color(hex: 0xFF8A4C), Color(hex: 0x6B4CFF), Color(hex: 0x1FA2A8)], accent: Color(hex: 0xFF8A4C)) }
        while colors.count < 3 { colors.append(colors[colors.count - 1].shifted(hue: 0.08)) }
        let boosted = colors.map { $0.boosted(minSaturation: 0.45, brightness: 0.85) }
        // Accent: the most saturated of the boosted colours, lifted for contrast on near-black.
        let accent = boosted.max { $0.saturation < $1.saturation }!.boosted(minSaturation: 0.6, brightness: 1.0)
        return Result(colors: boosted.map { Color(uiColor: $0) }, accent: Color(uiColor: accent))
    }

    static func downsample(_ image: UIImage, side: Int = 16) -> Thumbhash.RGBA? {
        guard let cg = image.cgImage else { return nil }
        var px = [UInt8](repeating: 0, count: side * side * 4)
        let ok: Bool = px.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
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
        return UIColor(hue: h, saturation: max(s, minSaturation), brightness: min(1, max(v, brightness * 0.8)), alpha: 1)
    }
    nonisolated func shifted(hue delta: CGFloat) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        return UIColor(hue: (h + delta).truncatingRemainder(dividingBy: 1), saturation: s, brightness: v, alpha: 1)
    }
}

/// Near-black ground with 2–3 large blurred blobs drifting on 14–22 s loops.
struct AmbientBackground: View {
    @Environment(Ambient.self) private var ambient
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var intensity: Double = 1

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                LinearGradient(colors: [Tokens.ground, Tokens.groundWarm], startPoint: .top, endPoint: .bottom)
                TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduceMotion)) { ctx in
                    let t = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate
                    ZStack {
                        blob(ambient.colors[safe: 0] ?? Tokens.fallbackAccent, size: w * 1.0, opacity: 0.62,
                             x: w * (0.25 + 0.12 * sin(t * 2 * .pi / 18)), y: h * (0.18 + 0.06 * cos(t * 2 * .pi / 18)))
                        blob(ambient.colors[safe: 1] ?? .purple, size: w * 0.9, opacity: 0.5,
                             x: w * (0.8 + 0.1 * cos(t * 2 * .pi / 22)), y: h * (0.45 + 0.08 * sin(t * 2 * .pi / 22)))
                        blob(ambient.colors[safe: 2] ?? .teal, size: w * 0.8, opacity: 0.45,
                             x: w * (0.35 + 0.14 * sin(t * 2 * .pi / 14 + 1)), y: h * (0.85 + 0.05 * cos(t * 2 * .pi / 14)))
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
