import SwiftUI

/// Live portraits as today's portrait in a gilt frame. Awake, the portrait moves behind its ridged plate as on
/// the Bento tile, turning with the phone's tilt. No sound.
struct TableFrame: View {
    /// Today's portrait. Nil when there is none to show.
    let portrait: Asset?
    let size: CGSize
    let wake: TableWake

    @Environment(Session.self) private var session
    @Environment(\.displayScale) private var displayScale
    @State private var driver = LenticularDriver()
    /// The portrait's motion, held only while the frame is awake.
    @State private var frames: (id: String, images: [UIImage])?

    var body: some View {
        // Drawn on a 128 × 166 sheet, but at its own size, so that the photo is as sharp as it can be.
        let unit = min(size.width / 128, size.height / 166)
        let outer = CGSize(width: 128 * unit, height: 166 * unit)
        let photo = CGSize(width: 102 * unit, height: 140 * unit)
        ZStack {
            RoundedRectangle(cornerRadius: 6 * unit)
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: Color(hex: 0xF0D28C), location: 0),
                            .init(color: Color(hex: 0x9A6C2C), location: 0.4),
                            .init(color: Color(hex: 0xE2BC72), location: 0.6),
                            .init(color: Color(hex: 0x7E5620), location: 1),
                        ],
                        startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .background { TableShadow(drop: wake.isOpen ? 14 : 7) }
                .frame(width: outer.width, height: outer.height)
            picture(photo)
                .overlay(Rectangle().strokeBorder(Color(hex: 0x5E3E14), lineWidth: 3 * unit))
        }
        .frame(width: size.width, height: size.height)
        .task(id: wake.moves) {
            if wake.moves { await driver.run() }
        }
        .task(id: wake.moves ? portrait?.id : nil) {
            guard wake.moves, let portrait, frames?.id != portrait.id else { return }
            let images = await LenticularFrames.load(portrait, client: session.client)
            if !Task.isCancelled, let images { frames = (portrait.id, images) }
        }
        .onChange(of: wake.isOpen) {
            if !wake.isOpen {
                frames = nil
                driver.level()
            }
        }
    }

    @ViewBuilder private func picture(_ photo: CGSize) -> some View {
        if let portrait {
            LenticularPlate(
                asset: portrait, frames: frames?.id == portrait.id ? frames?.images : nil,
                photoSize: photo, driver: driver, imageSize: .preview,
                maxPixel: Int((max(photo.width, photo.height) * displayScale * 1.4).rounded(.up)),
                framed: false
            )
            .id(portrait.id)
        } else {
            Color(hex: 0x23202A)
                .overlay {
                    Image(systemName: SpellLore.emblem(.livePortraits))
                        .font(.system(size: photo.width * 0.3, weight: .light))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .frame(width: photo.width, height: photo.height)
        }
    }
}
