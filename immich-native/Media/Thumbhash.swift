import Foundation
import UIKit

/// In-house ThumbHash decoder (port of Evan Wallace's reference implementation).
nonisolated enum Thumbhash {
    struct RGBA: Sendable {
        let width: Int
        let height: Int
        let pixels: [UInt8]
    }

    static func decode(base64: String) -> RGBA? {
        guard let data = Data(base64Encoded: base64), data.count >= 5 else { return nil }
        return decode([UInt8](data))
    }

    /// The photo's average color, read from the hash's header alone (no image decode): red, green, blue, alpha in 0...1.
    static func averageRGBA(base64: String) -> (r: Double, g: Double, b: Double, a: Double)? {
        guard let data = Data(base64Encoded: base64), data.count >= 5 else { return nil }
        let hash = [UInt8](data)
        let header = Int(hash[0]) | (Int(hash[1]) << 8) | (Int(hash[2]) << 16)
        let l = Double(header & 63) / 63
        let p = Double((header >> 6) & 63) / 31.5 - 1
        let q = Double((header >> 12) & 63) / 31.5 - 1
        let hasAlpha = (header >> 23) != 0
        let a = hasAlpha && hash.count > 5 ? Double(hash[5] & 15) / 15 : 1
        let b = l - 2 / 3 * p
        let r = (3 * l - b + q) / 2
        let g = r - q
        func clamp(_ v: Double) -> Double { min(1, max(0, v)) }
        return (clamp(r), clamp(g), clamp(b), a)
    }

    static func approximateAspectRatio(_ hash: [UInt8]) -> Double {
        guard hash.count >= 5 else { return 1 }
        let header = Int(hash[3])
        let hasAlpha = (hash[2] & 0x80) != 0
        let isLandscape = (hash[4] & 0x80) != 0
        let lx = isLandscape ? (hasAlpha ? 5 : 7) : header & 7
        let ly = isLandscape ? header & 7 : (hasAlpha ? 5 : 7)
        return ly == 0 ? 1 : Double(lx) / Double(ly)
    }

    static func decode(_ hash: [UInt8]) -> RGBA? {
        guard hash.count >= 5 else { return nil }
        let header24 = Int(hash[0]) | (Int(hash[1]) << 8) | (Int(hash[2]) << 16)
        let header16 = Int(hash[3]) | (Int(hash[4]) << 8)
        let lDC = Double(header24 & 63) / 63
        let pDC = Double((header24 >> 6) & 63) / 31.5 - 1
        let qDC = Double((header24 >> 12) & 63) / 31.5 - 1
        let lScale = Double((header24 >> 18) & 31) / 31
        let hasAlpha = (header24 >> 23) != 0
        let pScale = Double((header16 >> 3) & 63) / 63
        let qScale = Double((header16 >> 9) & 63) / 63
        let isLandscape = (header16 >> 15) != 0
        let lx = max(3, isLandscape ? (hasAlpha ? 5 : 7) : header16 & 7)
        let ly = max(3, isLandscape ? header16 & 7 : (hasAlpha ? 5 : 7))
        let aDC = hasAlpha && hash.count > 5 ? Double(hash[5] & 15) / 15 : 1
        let aScale = hasAlpha && hash.count > 5 ? Double(hash[5] >> 4) / 15 : 0

        let acStart = hasAlpha ? 6 : 5
        var acIndex = 0
        func decodeChannel(_ nx: Int, _ ny: Int, _ scale: Double) -> [Double]? {
            var ac: [Double] = []
            for cy in 0..<ny {
                var cx = cy > 0 ? 0 : 1
                while cx * ny < nx * (ny - cy) {
                    let byteIndex = acStart + (acIndex >> 1)
                    guard byteIndex < hash.count else { return nil }
                    let v = (Int(hash[byteIndex]) >> ((acIndex & 1) << 2)) & 15
                    ac.append((Double(v) / 7.5 - 1) * scale)
                    acIndex += 1
                    cx += 1
                }
            }
            return ac
        }
        guard let lAC = decodeChannel(lx, ly, lScale),
              let pAC = decodeChannel(3, 3, pScale * 1.25),
              let qAC = decodeChannel(3, 3, qScale * 1.25) else { return nil }
        let aAC = hasAlpha ? (decodeChannel(5, 5, aScale) ?? []) : []

        let ratio = approximateAspectRatio(hash)
        let w = Int((ratio > 1 ? 32 : 32 * ratio).rounded())
        let h = Int((ratio > 1 ? 32 / ratio : 32).rounded())
        guard w > 0, h > 0 else { return nil }
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        let nfx = max(lx, hasAlpha ? 5 : 3)
        let nfy = max(ly, hasAlpha ? 5 : 3)
        var fx = [Double](repeating: 0, count: nfx)
        var fy = [Double](repeating: 0, count: nfy)
        var i = 0
        for y in 0..<h {
            for x in 0..<w {
                var l = lDC, p = pDC, q = qDC, a = aDC
                for cx in 0..<nfx { fx[cx] = cos(Double.pi / Double(w) * (Double(x) + 0.5) * Double(cx)) }
                for cy in 0..<nfy { fy[cy] = cos(Double.pi / Double(h) * (Double(y) + 0.5) * Double(cy)) }

                var j = 0
                for cy in 0..<ly {
                    var cx = cy > 0 ? 0 : 1
                    let fy2 = fy[cy] * 2
                    while cx * ly < lx * (ly - cy) {
                        if j < lAC.count { l += lAC[j] * fx[cx] * fy2 }
                        cx += 1; j += 1
                    }
                }
                j = 0
                for cy in 0..<3 {
                    var cx = cy > 0 ? 0 : 1
                    let fy2 = fy[cy] * 2
                    while cx < 3 - cy {
                        let f = fx[cx] * fy2
                        if j < pAC.count { p += pAC[j] * f; q += qAC[j] * f }
                        cx += 1; j += 1
                    }
                }
                if hasAlpha {
                    j = 0
                    for cy in 0..<5 {
                        var cx = cy > 0 ? 0 : 1
                        let fy2 = fy[cy] * 2
                        while cx < 5 - cy {
                            if j < aAC.count { a += aAC[j] * fx[cx] * fy2 }
                            cx += 1; j += 1
                        }
                    }
                }
                let b = l - 2.0 / 3.0 * p
                let r = (3 * l - b + q) / 2
                let g = r - q
                rgba[i] = UInt8(max(0, 255 * min(1, r)))
                rgba[i + 1] = UInt8(max(0, 255 * min(1, g)))
                rgba[i + 2] = UInt8(max(0, 255 * min(1, b)))
                rgba[i + 3] = UInt8(max(0, 255 * min(1, a)))
                i += 4
            }
        }
        return RGBA(width: w, height: h, pixels: rgba)
    }

    static func image(from rgba: RGBA) -> UIImage? {
        let data = Data(rgba.pixels)
        guard let provider = CGDataProvider(data: data as CFData),
              let cg = CGImage(width: rgba.width, height: rgba.height, bitsPerComponent: 8, bitsPerPixel: 32,
                               bytesPerRow: rgba.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        return UIImage(cgImage: cg)
    }

    nonisolated(unsafe) private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 4000
        return c
    }()

    /// Decoded placeholder image, cached by hash.
    static func image(base64: String) -> UIImage? {
        if let hit = cache.object(forKey: base64 as NSString) { return hit }
        guard let rgba = decode(base64: base64), let img = image(from: rgba) else { return nil }
        cache.setObject(img, forKey: base64 as NSString)
        return img
    }
}
