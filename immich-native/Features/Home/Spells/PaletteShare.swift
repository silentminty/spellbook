import SwiftUI
import UIKit

extension SpellPalette.Stats {
    /// The year in numbers: the six tiles on the label chip's page and on the shared image.
    var tiles: [(title: String, value: String)] {
        let videoTime = Duration.milliseconds(videoDurationMs)
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2))
        let busiest = busiestDay.map { "\(LocalClock.string($0.date, .dayMonth)) · \($0.count.formatted())" } ?? "—"
        let cities = "\(cityCount.formatted()) \(cityCount == 1 ? "city" : "cities")"
        let countries = "\(countryCount.formatted()) \(countryCount == 1 ? "country" : "countries")"
        return [
            ("Photos and videos", count.formatted()),
            ("Videos", "\(videoCount.formatted()) · \(videoTime)"),
            ("Favorites", favoriteCount.formatted()),
            ("Places", "\(cities) · \(countries)"),
            ("Busiest day", busiest),
            ("Longest streak", "\(longestStreak.formatted()) \(longestStreak == 1 ? "day" : "days")"),
        ]
    }
}

/// The picture the share orb sends: the page's title, the fan and the year in numbers.
struct PaletteShareCard: View {
    static let size = CGSize(width: 360, height: 480)

    let page: SpellPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "\(page.year) palette")
                    .font(.system(size: 40, weight: .thin))
                Text(palettePhotoCount(page.stats.count))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.7))
            }
            PaletteMiniFan(page: page, current: nil, size: CGSize(width: 320, height: 190))
                .frame(maxWidth: .infinity)
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 2), spacing: 8
            ) {
                ForEach(Array(page.stats.tiles.enumerated()), id: \.offset) { _, tile in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tile.title).font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                        Text(tile.value).font(.footnote.weight(.semibold)).monospacedDigit().lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(
            LinearGradient(colors: [Color(hex: 0x1B1824), Color(hex: 0x0B0A10)], startPoint: .top, endPoint: .bottom)
        )
        .environment(\.colorScheme, .dark)
    }

    /// Draws the card to an image at three times its point size.
    @MainActor static func image(for page: SpellPalette) -> UIImage? {
        let renderer = ImageRenderer(content: PaletteShareCard(page: page))
        renderer.scale = 3
        return renderer.uiImage
    }
}
