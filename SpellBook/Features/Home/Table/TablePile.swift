import SwiftUI

/// Today's photos as a pile of white-edged prints, four at a time. Swiping sideways brings the next one
/// to the front; a tap opens the front one. Drawn on a 300 × 330 sheet, scaled to `size`.
struct TablePile: View, Equatable {
    /// The photos of the day Home shows, newest first.
    let assets: [Asset]
    let emptyMessage: String?
    let size: CGSize
    let awake: Bool
    /// What VoiceOver calls the pile.
    let label: String
    /// The table is being edited: the pile isn't swiped through.
    let resting: Bool
    let onOpen: (Asset) -> Void

    @Environment(\.stationaryTable) private var stationary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @State private var front = 0
    @State private var drag: CGFloat = 0

    /// Everything but `onOpen`: the pile is only worked out again when it has something else to show.
    nonisolated static func == (a: TablePile, b: TablePile) -> Bool {
        a.awake == b.awake && a.resting == b.resting && a.size == b.size && a.label == b.label
            && a.emptyMessage == b.emptyMessage && a.assets == b.assets
    }

    /// Where each print lies, front first: shifted from the middle and tilted.
    private static let slots: [(x: CGFloat, y: CGFloat, tilt: Double)] = [
        (0, 0, 2), (34, 8, 10), (-30, 4, -8), (6, 12, -3),
    ]

    private var current: Int { assets.isEmpty ? 0 : front % assets.count }

    /// The prints on the table, front first.
    private var shown: [Asset] {
        (0..<min(Self.slots.count, assets.count)).map { assets[(current + $0) % assets.count] }
    }

    var body: some View {
        let unit = size.width / 300
        ZStack {
            if assets.isEmpty, let emptyMessage {
                Text(emptyMessage).foregroundStyle(Tokens.textSecondary)
            }
            ForEach(Array(shown.enumerated()), id: \.element.id) { depth, asset in
                let slot = Self.slots[depth]
                print(asset, front: depth == 0, unit: unit)
                    .rotationEffect(.degrees(slot.tilt))
                    // The paper sits 7 points above the middle of the sheet, leaving room for the name.
                    .offset(x: slot.x * unit + (depth == 0 ? drag : 0), y: (slot.y - 7) * unit)
                    .zIndex(Double(Self.slots.count - depth))
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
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
        .onKeyPress(keys: [.return, .space]) { _ in
            guard stationary, !resting else { return .ignored }
            open()
            return .handled
        }
        .onChange(of: assets.first?.id) { front = 0 }
        .accessibilityElement(children: .ignore)
        .contentShape(.accessibility, Rectangle())
        .accessibilityLabel(assets.isEmpty ? emptyMessage ?? label : label)
        .accessibilityValue(assets.count > 1 ? "\(current + 1) of \(assets.count)" : "")
        .accessibilityAddTraits(assets.isEmpty ? [] : .isButton)
        .accessibilityAction { open() }
        .accessibilityAction(named: "Next photo") { turn(1) }
        .accessibilityAction(named: "Previous photo") { turn(-1) }
    }

    private func open() {
        if let asset = shown.first { onOpen(asset) }
    }

    private func turn(_ step: Int) {
        guard assets.count > 1 else { return }
        // Reduce Motion: the next print is simply there; nothing slides.
        withAnimation(reduceMotion ? nil : Motion.spring) {
            front = (current + step + assets.count) % assets.count
            drag = 0
        }
    }

    private func print(_ asset: Asset, front: Bool, unit: CGFloat) -> some View {
        let photo = CGSize(width: 214 * unit, height: 257 * unit)
        // The longest side of the photo once it covers the print.
        let ratio = asset.ratio.isFinite && asset.ratio > 0 ? asset.ratio : 1
        let width = max(photo.width, photo.height * ratio)
        let pixels = Int((max(width, width / ratio) * displayScale).rounded(.up))
        return AssetImage(
            id: asset.id, thumbhash: asset.thumbhash, size: front ? .preview : .thumbnail,
            maxPixel: front ? pixels : nil, progressive: true
        )
        .frame(width: photo.width, height: photo.height)
        .overlay(alignment: .bottomTrailing) {
            if asset.isOnlyOnPhone { NotUploadedIcon(size: 11 * unit).padding(9 * unit) }
        }
        .padding(.top, 9 * unit)
        .frame(width: 232 * unit, height: 296 * unit, alignment: .top)
        .background(Color(hex: 0xF7F3EA))
        .background { TableShadow(drop: awake ? 9 : 5, opacity: awake ? 0.5 : 0.4) }
    }
}
