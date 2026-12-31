import SwiftUI

/// The golden book and the three sample photos, wherever `BookLayout` puts them.
struct ConnectBook: View {
    let placement: BookLayout.Placement
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            RadialGradient(
                colors: [Color(hex: 0xFFB450).opacity(0.2), .clear],
                center: .center, startRadius: 0, endRadius: 165
            )
            .frame(width: 330, height: 330)
            .scaleEffect(placement.glow)
            Image("ConnectBook").resizable().frame(width: 390, height: 390)
                .scaleEffect(placement.scale)

            ForEach(BookLayout.photos, id: \.id) { photo in
                BookPhoto(photo: photo, placement: placement)
            }
        }
        .frame(width: 390, height: 390)
        .position(placement.middle)
        .id(reduceMotion ? placement.photos : nil)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private struct BookPhoto: View {
    let photo: BookLayout.Photo
    let placement: BookLayout.Placement
    @State private var image: UIImage?

    /// The book is rebuilt when the window turns, and its photos shouldn't blink.
    private static var decoded: [String: UIImage] = [:]

    var body: some View {
        let shown = BookLayout.photo(photo, in: placement)
        let shape = RoundedRectangle(cornerRadius: 14)
        let gold = Color(hex: 0xFFE2A0)
        Group {
            if let image = image ?? Self.decoded[photo.id] {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Color.clear
            }
        }
        .frame(width: photo.size.width, height: photo.size.height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(gold.opacity(0.55), lineWidth: 1))
        .shadow(color: gold.opacity(0.32), radius: 12)
        .rotationEffect(.degrees(photo.angle))
        .bob(amplitude: 4, period: photo.period)
        .scaleEffect(shown.scale)
        .opacity(placement.photos == .inBook ? 0 : 1)
        .offset(shown.offset)
        .task {
            guard Self.decoded[photo.id] == nil else { return }
            image = await Self.thumbnail(photo.id)
            Self.decoded[photo.id] = image
        }
    }

    @concurrent private static func thumbnail(_ id: String) async -> UIImage? {
        guard let url = SampleLibrary.photoFile(id), let data = try? Data(contentsOf: url) else { return nil }
        return await ImagePipeline.decode(data, maxPixel: 640)
    }
}
