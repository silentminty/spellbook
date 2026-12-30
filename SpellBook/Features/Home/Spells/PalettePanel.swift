import SwiftUI

/// The iPad page's panel paint: the pulled-out month's three colors over a dark ground.
struct PalettePanelPaint: View {
    enum Edge { case trailing, bottom }

    let page: SpellPalette
    let selected: Int
    let edge: Edge

    private static let ground = Color(hex: 0x17141B)
    private static let paper: [UInt32] = [0xEFE1C9, 0xC98A4B, 0x6B5A8E]

    private var colors: [Color] {
        if selected == PalettePageLayout.labelIndex { return Self.paper.map { Color(hex: $0) } }
        guard page.months.indices.contains(selected), case .painted(let month) = page.months[selected] else {
            return [.clear]
        }
        return month.standout.colors.map { Color(hex: $0) }
    }

    var body: some View {
        let paint = colors.map { $0.opacity(0.32) }
        Group {
            switch edge {
            case .trailing:
                LinearGradient(colors: paint, startPoint: .top, endPoint: .bottom)
                    .background(Self.ground)
            case .bottom:
                // A month can be thousands of points tall: the paint runs across the first screen, then stays.
                VStack(spacing: 0) {
                    LinearGradient(colors: paint, startPoint: .topLeading, endPoint: .bottomTrailing)
                        .frame(height: 700)
                    LinearGradient(
                        colors: [paint.last ?? .clear, paint.last ?? .clear], startPoint: .top, endPoint: .bottom)
                }
                .background(Self.ground)
                .mask { UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26) }
            }
        }
        .shadow(color: .black.opacity(0.35), radius: 20)
        .accessibilityHidden(true)
    }
}

/// Square photos that fill the panel's width. With `hero` the first one is two squares wide and tall.
struct PalettePhotoGrid: View {
    let photos: [Asset]
    let width: CGFloat
    var hero = false
    /// A short tag for each photo, in the same order.
    var tags: [String] = []
    let open: (Asset) -> Void

    private let spacing: CGFloat = 6

    var body: some View {
        let columns = PalettePageLayout.photoColumns(width: width)
        let side = max(1, ((width - CGFloat(columns - 1) * spacing) / CGFloat(columns)).rounded(.down))
        let beside = hero ? 2 * (columns - 2) : 0
        VStack(alignment: .leading, spacing: spacing) {
            if hero, let first = photos.first {
                HStack(alignment: .top, spacing: spacing) {
                    tile(first, side: 2 * side + spacing)
                    grid(Array(photos.dropFirst().prefix(beside)), columns: columns - 2, side: side)
                }
            }
            grid(hero ? Array(photos.dropFirst(1 + beside)) : photos, columns: columns, side: side)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func grid(_ assets: [Asset], columns: Int, side: CGFloat) -> some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.fixed(side), spacing: spacing), count: columns),
            alignment: .leading, spacing: spacing
        ) {
            ForEach(assets) { tile($0, side: side) }
        }
        .frame(width: CGFloat(columns) * side + CGFloat(columns - 1) * spacing)
    }

    private func tile(_ asset: Asset, side: CGFloat) -> some View {
        let tag = tags.isEmpty ? nil : photos.firstIndex { $0.id == asset.id }.map { tags[$0] }
        return Button {
            open(asset)
        } label: {
            // Thumbnails turn grainy at the big square's size.
            AssetTile(
                asset: asset, size: side, radius: 9, showBadges: tag == nil,
                imageSize: side > 180 ? .preview : .thumbnail
            )
            .overlay(alignment: .bottomLeading) {
                if let tag {
                    Text(tag)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.6), in: Capsule())
                        .padding(6)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel([tag, asset.accessibilityLabel].compactMap { $0 }.joined(separator: ", "))
    }
}
