import SwiftUI

/// A soft shadow under something on the table, drawn once and stretched to fit, so nothing is blurred
/// while the table scrolls. Put it behind a rectangle; it reaches past its edges.
struct TableShadow: View {
    /// How far the shadow drops below the object.
    var drop: CGFloat = 8
    var opacity: Double = 0.55

    /// How far the soft edge reaches past the object.
    private static let reach: CGFloat = 16

    var body: some View {
        let cap = Self.reach * 2
        Image(uiImage: Self.image)
            .resizable(
                capInsets: EdgeInsets(top: cap, leading: cap, bottom: cap, trailing: cap), resizingMode: .stretch
            )
            .padding(-Self.reach)
            .offset(y: drop)
            .opacity(opacity)
            .allowsHitTesting(false)
    }

    private static let image: UIImage = {
        let side = reach * 4 + 2
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        return renderer.image { context in
            // Only the shadow is wanted, soft across the object's own edge: the shape is filled off the picture
            // and its shadow is thrown back onto it.
            context.cgContext.setShadow(
                offset: CGSize(width: side, height: 0), blur: reach * 0.75, color: UIColor.black.cgColor)
            UIColor.black.setFill()
            UIBezierPath(
                roundedRect: CGRect(x: reach - side, y: reach, width: side - 2 * reach, height: side - 2 * reach),
                cornerRadius: 8
            ).fill()
        }
    }()
}
