import SwiftUI

/// Today on iPad's Bento: up to four of the day's prints in a fan. A sideways swipe turns to the next or previous one,
/// a tap opens the front one in the Viewer.
struct PadTodayTile: View {
    /// The photos of the day Home shows, newest first.
    let assets: [Asset]
    /// "Today", or the newest day's name.
    let name: String
    let emptyMessage: String?
    let size: SpellTileSize
    /// Home is being edited: the prints aren't swiped through.
    let resting: Bool
    /// Opens a photo, and is told which photos are looked at from there.
    let onOpen: (Asset, @escaping (Asset) -> Void) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @State private var front = 0
    @State private var drag: CGFloat = 0

    /// Where a print lies, front first: shifted by parts of its own size, tilted and a little smaller.
    private static let slots: [(x: CGFloat, y: CGFloat, tilt: Double, scale: CGFloat)] = [
        (0, 0, 2, 1), (0.38, 0.03, 11, 0.93), (-0.38, 0.03, -10, 0.93), (0.03, 0.04, -3, 0.95),
    ]

    private var current: Int { assets.isEmpty ? 0 : front % assets.count }

    /// The prints on the tile, front first.
    private var shown: [Asset] {
        (0..<min(Self.slots.count, assets.count)).map { assets[(current + $0) % assets.count] }
    }

    private var line: String { SpellSubtitle.photoCount(assets.count) }

    var body: some View {
        SpellCardShell(size: size, glass: false) {
            GeometryReader { geometry in
                prints(in: geometry.size)
            }
            .background(
                LinearGradient(
                    colors: [Color(hex: 0x3C2A33), Color(hex: 0x1B1C2C)], startPoint: .topLeading,
                    endPoint: .bottomTrailing)
            )
            .overlay { SpellPhotoShade() }
            .overlay(alignment: .bottomLeading) { if !assets.isEmpty { caption } }
        }
        .gesture(
            HorizontalPan { translation, finished in
                guard !resting else { return }
                guard finished else {
                    drag = translation.width
                    return
                }
                if abs(translation.width) > 60, assets.count > 1 {
                    turn(translation.width < 0 ? 1 : -1)
                    Haptics.tick()
                } else {
                    withAnimation(reduceMotion ? nil : Motion.spring) { drag = 0 }
                }
            }
        )
        .onTapGesture { open() }
        .focusable()
        .onKeyPress(keys: [.return, .space]) { _ in
            guard !resting else { return .ignored }
            open()
            return .handled
        }
        .onChange(of: assets.first?.id) { front = 0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(assets.isEmpty ? emptyMessage ?? name : "\(name), \(line)")
        .accessibilityValue(assets.count > 1 ? "\(current + 1) of \(assets.count)" : "")
        .accessibilityAddTraits(assets.isEmpty ? [] : .isButton)
        .accessibilityAction { open() }
        .accessibilityAction(named: "Next photo") { turn(1) }
        .accessibilityAction(named: "Previous photo") { turn(-1) }
    }

    private func prints(in box: CGSize) -> some View {
        // Upright also in a wide spot, and not much taller than wide in a narrow one.
        let width = min(box.width * 0.48, box.height * 0.78)
        let height = min(box.height * 0.78, width * 1.6)
        let middle = box.height * 0.05 + box.height * 0.39
        return ZStack {
            if assets.isEmpty, let emptyMessage {
                Text(emptyMessage).foregroundStyle(Tokens.textSecondary)
                    .position(x: box.width / 2, y: box.height / 2)
            }
            ForEach(Array(shown.enumerated()), id: \.element.id) { depth, asset in
                let slot = Self.slots[depth]
                print(asset, front: depth == 0, size: CGSize(width: width, height: height))
                    .scaleEffect(slot.scale)
                    .rotationEffect(.degrees(slot.tilt))
                    .position(
                        x: box.width / 2 + slot.x * width + (depth == 0 ? drag : 0), y: middle + slot.y * height
                    )
                    .zIndex(Double(Self.slots.count - depth))
                    .transition(.opacity)
            }
        }
    }

    private func print(_ asset: Asset, front: Bool, size: CGSize) -> some View {
        // The longest side of the photo once it covers the print.
        let ratio = asset.ratio.isFinite && asset.ratio > 0 ? asset.ratio : 1
        let width = max(size.width, size.height * ratio)
        let pixels = Int((max(width, width / ratio) * displayScale).rounded(.up))
        let shape = RoundedRectangle(cornerRadius: min(20, size.width * 0.12), style: .continuous)
        return AssetImage(
            id: asset.id, thumbhash: asset.thumbhash, size: front ? .preview : .thumbnail,
            maxPixel: front ? pixels : nil, progressive: true
        )
        .frame(width: size.width, height: size.height)
        .overlay(alignment: .topTrailing) {
            if asset.isOnlyOnPhone { NotUploadedIcon(size: 11).padding(9) }
        }
        .clipShape(shape)
        .background { shape.fill(.black).shadow(color: .black.opacity(0.5), radius: 13, y: 8) }
    }

    private var caption: some View {
        let font: Font =
            switch size {
            case .large: .title3
            case .wide: .headline
            case .small: .subheadline
            }
        return VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(line).tabular()
            } icon: {
                Image(systemName: "photo.stack")
            }
            .labelStyle(SpellKickerLabelStyle())
            .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            Text(name).font(font.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
        .padding(.horizontal, size == .small ? 14 : 18)
        .padding(.bottom, size == .large ? 16 : 12)
        .allowsHitTesting(false)
    }

    private func open() {
        guard let asset = shown.first else { return }
        onOpen(asset) { photo in
            // Back from the Viewer, the print looked at last is in front.
            if let index = assets.firstIndex(where: { $0.id == photo.id }) { front = index }
        }
    }

    private func turn(_ step: Int) {
        guard assets.count > 1 else { return }
        // Reduce Motion: the next print is simply there; nothing slides.
        withAnimation(reduceMotion ? nil : Motion.spring) {
            front = (current + step + assets.count) % assets.count
            drag = 0
        }
    }
}
