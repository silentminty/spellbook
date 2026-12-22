import Testing
import UIKit
@testable import immich_native

struct LibraryYearImageTests {
    /// RGBA of the pixel at (x, y) of an image.
    private func pixel(_ image: UIImage, x: Int, y: Int) -> [UInt8] {
        let cg = image.cgImage!
        var data = [UInt8](repeating: 0, count: 4)
        let space = CGColorSpaceCreateDeviceRGB()
        let context = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(cg, in: CGRect(x: -x, y: -(cg.height - 1 - y), width: cg.width, height: cg.height))
        return data
    }

    private func solid(_ size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { c in
            UIColor.red.setFill()
            c.fill(CGRect(origin: .zero, size: size))
        }
    }

    @Test func roundedTileIsSquareWithTransparentCornersAndOpaqueMiddle() {
        let tile = LibraryYearTile(pixelSide: 80, scale: 3, radius: 3)
        let out = LibraryYearImages.render(solid(CGSize(width: 96, height: 64)), tile: tile)
        #expect(out.cgImage?.width == 80)
        #expect(out.cgImage?.height == 80)
        #expect(out.scale == 3)
        #expect(pixel(out, x: 0, y: 0)[3] == 0)
        #expect(pixel(out, x: 79, y: 79)[3] == 0)
        #expect(pixel(out, x: 40, y: 40) == [255, 0, 0, 255])
        // Aspect fill: even the middle of the short edge is covered.
        #expect(pixel(out, x: 40, y: 0)[3] == 255)
    }
}
