import SwiftUI

extension View {
    /// A drawing made on a sheet of `width` × `height`, scaled to fit an object of `size`.
    func tableSheet(_ width: CGFloat, _ height: CGFloat, in size: CGSize) -> some View {
        frame(width: width, height: height, alignment: .topLeading)
            .scaleEffect(min(size.width / width, size.height / height))
            .frame(width: size.width, height: size.height)
    }

    /// One piece of a drawing, at its place on the sheet.
    func onSheet(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> some View {
        frame(width: width, height: height).offset(x: x, y: y)
    }
}

/// The soft shadow under something round. It is a gradient, not a blur.
struct TableSpotShadow: View {
    var opacity: Double = 0.55

    var body: some View {
        Ellipse()
            .fill(EllipticalGradient(colors: [.black.opacity(opacity), .black.opacity(opacity * 0.6), .clear]))
            .allowsHitTesting(false)
    }
}

extension EnvironmentValues {
    /// All objects on the stationary board are in view, even without a scroll view.
    @Entry var stationaryTable = false
}
