import SwiftUI

/// How far Search's scroll view is scrolled.
final class SearchSheetScroll {
    var offset: CGFloat = 0
    /// A finger drags it, or it still glides from a drag.
    var isDragged = false
    /// Where it was when the finger came down, and where it was let go.
    var start: CGFloat = 0
    var released: CGFloat?
    /// Where the top of the grid of photos is, from the top of the scroll view.
    var gridTop: CGFloat = 0
}

/// Lets the sheet rest only half way up or at full height; in the photos the page stops where it glides to.
struct SearchSheetSnap: ScrollTargetBehavior {
    let scroll: SearchSheetScroll
    let full: CGFloat

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        // It is also asked when the page lays itself out, and again during a glide.
        guard scroll.isDragged, full > 0 else { return }
        // With no speed left, a finger has stopped a glide: what counts then is where it stopped it.
        let released = context.velocity.dy == 0 ? scroll.offset : scroll.released ?? scroll.offset
        scroll.released = released
        target.rect.origin.y = SearchSheet.settle(
            start: scroll.start, released: released, target: target.rect.minY, velocity: context.velocity.dy,
            full: full)
    }
}

/// VoiceOver's way to raise the sheet and to get the bubbles back.
struct SearchSheetActions: ViewModifier {
    let isOn: Bool
    let isFull: Bool
    let move: (CGFloat) -> Void
    let full: CGFloat

    func body(content: Content) -> some View {
        content.accessibilityActions {
            if isOn {
                if isFull {
                    Button("Show bubbles") { move(0) }
                } else {
                    Button("Show all photos") { move(full) }
                }
            }
        }
    }
}

/// The sheet's glass, with its top corners round.
struct SearchSheetGlass: View {
    var panel = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: panel ? 36 : 32, bottomLeadingRadius: panel ? 36 : 0,
            bottomTrailingRadius: panel ? 36 : 0, topTrailingRadius: panel ? 36 : 32, style: .continuous)
        Group {
            if reduceTransparency {
                shape.fill(Tokens.solidGlass)
            } else {
                shape.fill(.ultraThinMaterial).overlay(shape.fill(Color(hex: 0x181A24, opacity: 0.45)))
            }
        }
        .overlay(shape.strokeBorder(Tokens.glassStroke, lineWidth: 1))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The first results: the best match large, two rows beside it.
struct SearchTopPhotos: View {
    let photos: [Asset]
    let layout: SearchPhotoGrid
    /// The first photo is the newest, not the best match.
    var isNewest = false
    var like: ((Asset) -> Void)? = nil
    let open: (Asset) -> Void

    @Environment(\.searchHovers) private var hovers

    var body: some View {
        let spacing = SearchPhotoGrid.spacing
        let small = layout.side
        let big = small * 2 + spacing
        HStack(alignment: .top, spacing: spacing) {
            if let best = photos.first {
                tile(best, side: big, radius: 26, size: .preview)
                    .accessibilityLabel("\(isNewest ? "Newest" : "Best match"), \(best.accessibilityLabel)")
                    .sheen(cornerRadius: 26)
            }
            let neighbors = photos.dropFirst()
            let across = layout.columns - 2
            VStack(alignment: .leading, spacing: spacing) {
                HStack(spacing: spacing) {
                    ForEach(neighbors.prefix(across)) { tile($0, side: small, radius: 16, size: .thumbnail) }
                }
                HStack(spacing: spacing) {
                    ForEach(neighbors.dropFirst(across)) { tile($0, side: small, radius: 16, size: .thumbnail) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .bloom()
    }

    private func tile(_ asset: Asset, side: CGFloat, radius: CGFloat, size: ImageSize) -> some View {
        AssetTile(asset: asset, size: side, radius: radius, imageSize: size, hoverEnabled: hovers)
            .onTapGesture { open(asset) }
            .moreLikeThisMenu(asset, like)
    }
}
