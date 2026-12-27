import SwiftUI

/// Grid tile: thumbhash → thumbnail, badges, selection, hover, zoom source.
struct AssetTile: View {
    let asset: Asset
    var size: CGFloat
    var radius: CGFloat = Tokens.radiusTile
    var showBadges = true
    var selected: Bool? = nil
    var imageSize: ImageSize = .thumbnail
    var maxPixel: Int? = nil
    /// Pointer lift effect; off on touch-only layouts, where it does nothing but costs a hover interaction per tile.
    var hoverEnabled = true

    @Environment(\.zoomNamespace) private var ns

    var body: some View {
        AssetImage(id: asset.id, thumbhash: asset.thumbhash, size: imageSize, maxPixel: maxPixel)
            .frame(width: size, height: size)
            .overlay { if showBadges && size >= 56 { badges } }
            .overlay { if let selected { selectionOverlay(selected) } }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .zoomSource(asset.id, ns)
            .modifier(PointerLift(on: hoverEnabled))
            .accessibilityElement()
            .accessibilityLabel(asset.accessibilityLabel)
            .accessibilityAddTraits(.isButton)
            .accessibilityAddTraits(selected == true ? .isSelected : [])
    }

    private var badges: some View {
        ZStack {
            VStack {
                HStack(alignment: .top) {
                    if asset.isLivePhoto {
                        Image(systemName: "livephoto").badgeStyle()
                    }
                    Spacer()
                    if let n = asset.stackCount, n > 1 {
                        HStack(spacing: 2) {
                            Image(systemName: "square.stack.fill"); Text("\(n)")
                        }.badgeStyle()
                    }
                }
                Spacer()
                HStack(alignment: .bottom) {
                    if asset.isFavorite {
                        Image(systemName: "heart.fill").badgeStyle()
                    }
                    Spacer()
                    if asset.isOnlyOnPhone {
                        HStack(spacing: 2) {
                            Image(systemName: Asset.notUploadedSymbol)
                            if asset.isVideo, let d = asset.durationMs { Text(LocalClock.duration(ms: d)).tabular() }
                        }.badgeStyle()
                    } else if asset.isVideo, let d = asset.durationMs {
                        Text(LocalClock.duration(ms: d)).tabular().badgeStyle()
                    } else if asset.isVideo {
                        Image(systemName: "play.fill").badgeStyle()
                    }
                }
            }
            .padding(5)
        }
        .accessibilityHidden(true)
    }

    private func selectionOverlay(_ on: Bool) -> some View {
        ZStack(alignment: .bottomTrailing) {
            if on {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.black.opacity(0.25))
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.white, lineWidth: 2)
            }
            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                .font(.system(size: min(22, size * 0.28), weight: .semibold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(on ? .black : .white, on ? Color.white : .clear)
                .shadow(color: .black.opacity(0.5), radius: 3)
                .padding(6)
        }
        .animation(Motion.snappy, value: on)
    }
}

private extension View {
    func badgeStyle() -> some View {
        font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.black.opacity(0.55)))
    }
}

/// The mark of a photo that is only on this phone, in the bottom right corner of a print or card.
struct NotUploadedIcon: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: Asset.notUploadedSymbol)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(.white)
            .padding(size * 0.5)
            .background(Circle().fill(Color.black.opacity(0.45)))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// `.hoverEffect(.lift)` where a pointer can be used.
private struct PointerLift: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.hoverEffect(.lift) } else { content }
    }
}
