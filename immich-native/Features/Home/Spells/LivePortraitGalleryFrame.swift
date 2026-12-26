import AVFoundation
import SwiftUI

enum LivePortraitGalleryStyle {
    static let gilt = LinearGradient(
        colors: [Color(hex: 0xF0CE8A), Color(hex: 0x9C692E), Color(hex: 0xC99B57), Color(hex: 0x63401E)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
}

struct LivePortraitGalleryFrame: View {
    let asset: Asset
    let label: String
    let accessibilityLabel: String
    let frame: LivePortraitWall.Frame
    let height: CGFloat
    let spotlight: Bool
    let dimmed: Bool
    /// Lifted into Step closer: the photo and its label leave the wall; the wires stay.
    var lifted = false
    /// The photo is on its way from or to the Home tile; the frame hangs empty.
    var isEmpty = false
    /// False when the wall is zoomed far out: the labels would run into the frames below.
    var showsLabel = true
    let player: AVPlayer?
    let motionVisible: Bool
    let open: () -> Void

    private var width: CGFloat { frame.rect.width }

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear.allowsHitTesting(false).accessibilityHidden(true)

            if spotlight {
                RadialGradient(
                    colors: [Color(hex: 0xFFCA78).opacity(0.40), Color(hex: 0xF6A44D).opacity(0.14), .clear],
                    center: UnitPoint(x: 0.5, y: 0.30), startRadius: 4, endRadius: max(82, width)
                )
                .frame(width: max(164, width * 2), height: frame.rect.maxY + 55)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .transition(.opacity)
            }

            if frame.hangsFromRail, frame.rect.minY > 0 {
                Path { path in
                    let left = width * 0.24
                    let right = width * 0.76
                    path.move(to: CGPoint(x: left + 3, y: 0))
                    path.addLine(to: CGPoint(x: left, y: frame.rect.minY))
                    path.move(to: CGPoint(x: right - 3, y: 0))
                    path.addLine(to: CGPoint(x: right, y: frame.rect.minY))
                }
                .stroke(Color(hex: 0xC69A5E).opacity(dimmed ? 0.32 : 0.63), lineWidth: 0.75)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }

            Button(action: open) {
                VStack(spacing: 7) {
                    picture
                    Text(label)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color(hex: 0x392619))
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 3)
                        .frame(maxWidth: max(44, width))
                        .background(Color(hex: 0xE9D7AE), in: RoundedRectangle(cornerRadius: 2))
                        .opacity(showsLabel ? 1 : 0)
                }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .brightness(dimmed ? -0.13 : 0)
            .opacity(lifted ? 0 : 1)
            .accessibilityLabel(accessibilityLabel)
            .offset(y: frame.rect.minY)
        }
        .frame(width: width, height: height)
    }

    private var picture: some View {
        ZStack {
            // Zoomed-in frames get the sharper preview, over the thumbnail.
            AssetImage(
                id: asset.id, thumbhash: asset.thumbhash, size: frame.rect.height > 220 ? .preview : .thumbnail,
                progressive: true)
            if let player {
                PlayerLayerView(player: player, gravity: .resizeAspectFill)
                    .opacity(motionVisible ? 1 : 0)
            }
        }
        .opacity(isEmpty ? 0 : 1)
        .frame(width: width, height: frame.rect.height)
        .background(Color(hex: 0x1E130E))
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .overlay {
            RoundedRectangle(cornerRadius: 2)
                .strokeBorder(LivePortraitGalleryStyle.gilt, lineWidth: 5)
            RoundedRectangle(cornerRadius: 1)
                .strokeBorder(Color.black.opacity(0.5), lineWidth: 1)
                .padding(5)
        }
        .overlay(alignment: .bottomTrailing) {
            if player != nil && motionVisible {
                Label("LIVE", systemImage: "livephoto")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 3)
                    .background(.black.opacity(0.72), in: Capsule())
                    .padding(8)
                    .accessibilityHidden(true)
            }
        }
        .shadow(color: .black.opacity(0.64), radius: 8, y: 8)
        .shadow(color: Color(hex: 0xFFBB68).opacity(spotlight ? 0.74 : 0), radius: 15)
    }
}

struct LivePortraitYearPlaque: View {
    let year: Int

    var body: some View {
        Text(String(year))
            .font(.system(.subheadline, design: .serif).weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(Color(hex: 0x301D13))
            .frame(width: 62, height: 30)
            .background(LivePortraitGalleryStyle.gilt, in: RoundedRectangle(cornerRadius: 2))
            .overlay {
                RoundedRectangle(cornerRadius: 1)
                    .strokeBorder(Color(hex: 0x50301A).opacity(0.65), lineWidth: 0.75)
                    .padding(3)
            }
            .shadow(color: .black.opacity(0.56), radius: 5, y: 4)
            .accessibilityAddTraits(.isHeader)
    }
}
