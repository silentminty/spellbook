import SwiftUI

/// Whether a jump list is a sheet, and how large.
nonisolated enum JumpSheet {
    static let width = 660.0
    /// One row and the gap under it.
    static let row = 48.0

    /// Only iPad's windows are this large; iPhone and narrow windows keep the full screen.
    static func fits(_ window: CGSize) -> Bool { window.width >= 760 && window.height >= 600 }

    /// As high as its rows need, with some of the page still showing above and below.
    static func height(header: Double, rows: Int, window: CGSize) -> Double {
        min(header + Double(rows) * row, window.height - 80)
    }
}

/// The dark glass under a jump list: over the whole screen, or as a sheet in the middle of a large window. A tap beside
/// the sheet closes it.
struct JumpPanel<Content: View>: View {
    /// How high the list is without its rows.
    let header: Double
    let rows: Int
    let onClose: () -> Void
    /// The list, and whether it is on a sheet.
    @ViewBuilder let content: (Bool) -> Content

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        GeometryReader { window in
            let isSheet = JumpSheet.fits(window.size)
            ZStack {
                if isSheet {
                    Color.black.opacity(0.42)
                        .ignoresSafeArea()
                        .onTapGesture(perform: onClose)
                        .accessibilityHidden(true)
                } else {
                    glass(in: Rectangle()).ignoresSafeArea()
                }
                content(isSheet)
                    .padding(.horizontal, isSheet ? 32 : 20)
                    .padding(.top, isSheet ? 24 : 12)
                    .frame(
                        maxWidth: isSheet ? JumpSheet.width : .infinity,
                        maxHeight: isSheet
                            ? JumpSheet.height(header: header, rows: rows, window: window.size) : .infinity
                    )
                    .background { if isSheet { sheet } }
            }
            .frame(width: window.size.width, height: window.size.height)
        }
    }

    private var sheet: some View {
        let shape = RoundedRectangle(cornerRadius: 38, style: .continuous)
        return glass(in: shape)
            .overlay { shape.strokeBorder(.white.opacity(0.22), lineWidth: 1) }
            .shadow(color: .black.opacity(0.6), radius: 45, y: 40)
            // A tap between the rows stays on the sheet.
            .contentShape(shape)
            .onTapGesture {}
            .accessibilityHidden(true)
    }

    private func glass(in shape: some Shape) -> some View {
        shape
            .fill(reduceTransparency ? AnyShapeStyle(Tokens.solidGlass) : AnyShapeStyle(.ultraThinMaterial))
            .overlay(shape.fill(Color.black.opacity(reduceTransparency ? 0 : 0.58)))
    }
}
