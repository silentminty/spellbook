import SwiftUI

/// Wide world as a glass ring with today's panorama on it and a small figure inside. Awake, the panorama turns.
/// Drawn on a 200 × 130 sheet: the far side of the ring, the figure, then the near side at half strength.
struct TableRing: View {
    /// Today's place. Nil until there is one.
    let photo: Asset?
    let size: CGSize
    let wake: TableWake

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let unit = min(size.width / 200, size.height / 130)
        let strip = TableArt.RingStrip(ratio: photo?.ratio ?? 4, isSphere: photo?.isPhotoSphere ?? false)
        // The longest side the panorama is shown at.
        let pixels = Int((max(strip.width, strip.height) * unit * displayScale).rounded(.up))
        ZStack(alignment: .topLeading) {
            Ellipse().fill(Color(hex: 0xFFBE82, opacity: 0.28)).onSheet(14, 70, 172, 44)
            TableTurning(moves: wake.moves && photo != nil) { seconds in
                let offsets = TableArt.ringOffsets(seconds: seconds, strip: strip)
                ZStack(alignment: .topLeading) {
                    side(front: false, strip: strip, offset: offsets.far, pixels: pixels)
                    figure
                    side(front: true, strip: strip, offset: offsets.near, pixels: pixels).opacity(0.5)
                }
                .frame(width: 200, height: 130, alignment: .topLeading)
            }
            .onSheet(0, 0, 200, 130)
            Ellipse().stroke(Color.white.opacity(0.55), lineWidth: 1.5).onSheet(10, 16, 180, 48)
        }
        .tableSheet(200, 130, in: size)
    }

    /// The band on one side of the ring.
    private func side(front: Bool, strip: TableArt.RingStrip, offset: CGFloat, pixels: Int) -> some View {
        let top: CGFloat = front ? 38 : 14
        return ZStack(alignment: .topLeading) {
            // Under the photo on the far side only: on the near side it would show through and dim the figure.
            if !front || photo == nil {
                LinearGradient(colors: [Color(hex: 0x1E3A5F), Color(hex: 0x0B1626)], startPoint: .top, endPoint: .bottom)
                    .onSheet(10, top, TableArt.ringWidth, TableArt.ringBand)
            }
            if let photo {
                ForEach(0..<(strip.wraps ? 2 : 1), id: \.self) { copy in
                    AssetImage(id: photo.id, thumbhash: photo.thumbhash, size: .preview, maxPixel: pixels, progressive: true)
                        .id(photo.id)
                        .onSheet(10 + offset + CGFloat(copy) * strip.width,
                                 top + (TableArt.ringBand - strip.height) / 2, strip.width, strip.height)
                }
            }
        }
        .frame(width: 200, height: 130, alignment: .topLeading)
        .clipShape(RingBand(front: front))
    }

    private var figure: some View {
        ZStack(alignment: .topLeading) {
            Circle().fill(.white).onSheet(96, 62, 8, 8)
            Capsule().fill(.white).onSheet(95, 71, 10, 22)
        }
    }
}

/// One side of the ring between its two rims, in the sheet's own points.
private nonisolated struct RingBand: Shape {
    let front: Bool

    func path(in rect: CGRect) -> Path {
        // Half of each rim: the lower halves for the near side, the upper ones for the far side.
        Path { path in
            let flat = CGAffineTransform(a: 90, b: 0, c: 0, d: 24, tx: 100, ty: 40)
            path.addArc(center: .zero, radius: 1, startAngle: .degrees(180), endAngle: .degrees(front ? 0 : 360),
                        clockwise: front, transform: flat)
            let low = CGAffineTransform(a: 90, b: 0, c: 0, d: 24, tx: 100, ty: 86)
            path.addArc(center: .zero, radius: 1, startAngle: .degrees(front ? 0 : 360), endAngle: .degrees(180),
                        clockwise: !front, transform: low)
            path.closeSubpath()
        }
    }
}
