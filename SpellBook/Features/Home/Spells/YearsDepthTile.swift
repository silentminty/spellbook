import SwiftUI

/// Where the tile is between two years. Only the photos and the date line read the position, so a swipe draws
/// nothing else again.
@Observable final class YearsDepthMotion {
    /// In years from the newest.
    var position = 0.0
    /// The tile's width, which says how far the finger goes for one year.
    @ObservationIgnored var tileWidth = 0.0
    // The words in the tile's corner, for the flight to the corridor to draw its own.
    @ObservationIgnored var size = SpellTileSize.large
    @ObservationIgnored var kickers: [String] = []
    /// The room the words take, with their padding.
    @ObservationIgnored var wordsSize = CGSize.zero
}

/// The Years ago today tile on iPhone: one year's cover fills it, and inside it are windows into the years before.
/// A swipe only moves and scales the photos that are already there.
struct YearsDepthTile: View {
    /// One year's photo on the tile.
    struct Layer: Identifiable {
        /// Its place among all the years, newest first.
        let index: Int
        let year: Int
        let cover: Asset
        var id: Int { year }
    }

    let size: SpellTileSize
    /// Newest first, so an older year is drawn on top of the newer one that holds it.
    let layers: [Layer]
    /// The date line of every year, newest first.
    let kickers: [String]
    /// The year that fills the tile at rest.
    let front: Int
    let motion: YearsDepthMotion
    /// False until the tile has been on screen: only thumbnails are loaded before that.
    let loadsSharp: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @State private var words = CGSize.zero

    var body: some View {
        GeometryReader { geometry in
            let tile = geometry.size
            let windows = YearsWindows(tile: tile, size: size, words: words)
            ZStack {
                Color(hex: 0x0E0C12)
                if reduceMotion {
                    // A crossfade from one year to the next, with nothing moving.
                    photos(windows, fixed: Double(front)).id(front).transition(.opacity)
                } else {
                    photos(windows, fixed: nil)
                }
                shade
            }
            .frame(width: tile.width, height: tile.height)
            .overlay(alignment: .bottomLeading) { title(tileWidth: tile.width) }
            .clipped()
            .onChange(of: tile.width, initial: true) { motion.tileWidth = tile.width }
            .onChange(of: size, initial: true) { motion.size = size }
            .onChange(of: kickers, initial: true) { motion.kickers = kickers }
        }
    }

    private func photos(_ windows: YearsWindows, fixed: Double?) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(layers) { layer in
                YearsDepthLayer(motion: motion, fixed: fixed, index: layer.index, windows: windows) {
                    picture(layer, tile: windows.tile)
                }
                .transition(.identity)
            }
        }
        .frame(width: windows.tile.width, height: windows.tile.height, alignment: .topLeading)
    }

    private func picture(_ layer: Layer, tile: CGSize) -> some View {
        let sharp = loadsSharp && YearsWindows.isSharp(layer.index, front: front)
        let asset = layer.cover
        return ZStack {
            AssetImage(
                id: asset.id, thumbhash: asset.thumbhash, size: sharp ? .preview : .thumbnail,
                maxPixel: sharp
                    ? YearsWindows.pixels(ratio: asset.ratio, tile: tile, displayScale: displayScale) : nil,
                progressive: sharp
            )
            // A better cover, once the people are known, fades in.
            .id(asset.id)
            .transition(.opacity)
        }
        .animation(Motion.fade, value: asset.id)
        .frame(width: tile.width, height: tile.height)
    }

    private var shade: some View {
        let shade = YearsDepthShade(size)
        let dark = Color(hex: YearsDepthShade.color)
        return LinearGradient(
            stops: [
                .init(color: dark.opacity(0), location: shade.clear),
                .init(color: dark.opacity(shade.darkest), location: shade.dark),
            ], startPoint: shade.start, endPoint: shade.end)
    }

    private func title(tileWidth: Double) -> some View {
        YearsDepthTitle(size: size, tileWidth: tileWidth) {
            ZStack(alignment: .leading) {
                // Room for the longest line, so the windows stay put while the year changes.
                Text(kickers.max { $0.count < $1.count } ?? "").hidden()
                YearsDepthKicker(motion: motion, fixed: reduceMotion ? Double(front) : nil, kickers: kickers)
            }
        } measured: {
            words = $0
            motion.wordsSize = $0
        }
    }
}

/// The dark that keeps the words readable: from the left on the short wide tile, from the bottom on the others.
struct YearsDepthShade {
    static let color: UInt32 = 0x08060E
    let start: UnitPoint
    let end: UnitPoint
    /// Where the dark starts and where it is full, along the way from `start` to `end`.
    let clear: Double
    let dark: Double
    let darkest: Double

    init(_ size: SpellTileSize) {
        if size == .wide {
            (start, end, clear, dark, darkest) = (.trailing, .leading, 0.38, 1, 0.72)
        } else {
            (start, end, clear, dark, darkest) = (.top, .bottom, 0.35, 1, 0.8)
        }
    }
}

/// The date line and the name in the tile's corner.
struct YearsDepthTitle<Kicker: View>: View {
    let size: SpellTileSize
    let tileWidth: Double
    @ViewBuilder let kicker: Kicker
    var measured: (CGSize) -> Void = { _ in }

    var body: some View {
        let font: Font =
            switch size {
            case .large: .title3
            case .wide: .headline
            case .small: .subheadline
            }
        VStack(alignment: .leading, spacing: 4) {
            Label {
                kicker.tabular()
            } icon: {
                Image(systemName: SpellLore.emblem(.yearsAgoToday))
            }
            .labelStyle(SpellKickerLabelStyle())
            .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            Text(SpellID.yearsAgoToday.title).font(font.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
        .padding(.leading, size == .small ? 14 : 18)
        .padding(.bottom, size == .large ? 16 : 12)
        .onGeometryChange(for: CGSize.self) {
            $0.size
        } action: {
            measured($0)
        }
        // The wide tile keeps its right side for the windows, whatever the text size.
        .frame(maxWidth: size == .wide ? tileWidth * 0.56 : tileWidth, alignment: .leading)
    }
}

/// One year's photo where the position puts it.
private struct YearsDepthLayer<Picture: View>: View {
    let motion: YearsDepthMotion
    /// Reduce Motion: the position stands still here.
    let fixed: Double?
    let index: Int
    let windows: YearsWindows
    @ViewBuilder let picture: Picture

    var body: some View {
        picture.modifier(YearsDepthPlace(position: fixed ?? motion.position, index: index, windows: windows))
    }
}

/// Scales a tile-sized photo into its window. Animating the position grows every window along the same zoom.
private struct YearsDepthPlace: ViewModifier, Animatable {
    var position: Double
    let index: Int
    let windows: YearsWindows

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    func body(content: Content) -> some View {
        let window = windows.window(ahead: YearsWindows.ahead(of: index, at: position))
        // Sizes on screen, given before the scaling.
        let corner = window.corner / window.scale
        let edge = window.edge / window.scale
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        content
            .clipShape(shape)
            .background { shape.fill(.black).shadow(color: .black.opacity(0.5), radius: 12, y: 8) }
            .overlay {
                RoundedRectangle(cornerRadius: corner + edge, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.85), lineWidth: edge)
                    .padding(-edge)
                    .opacity(edge > 0 ? 1 : 0)
            }
            .scaleEffect(
                window.scale,
                anchor: UnitPoint(
                    x: windows.point.x / windows.tile.width, y: windows.point.y / windows.tile.height)
            )
            .opacity(window.opacity)
    }
}

private struct YearsDepthKicker: View {
    let motion: YearsDepthMotion
    let fixed: Double?
    let kickers: [String]

    var body: some View {
        YearsDepthKickerText(position: fixed ?? motion.position, kickers: kickers)
    }
}

/// Changes halfway through a swipe, also while the tile settles.
private struct YearsDepthKickerText: View, Animatable {
    var position: Double
    let kickers: [String]

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        Text(kickers.isEmpty ? "" : kickers[YearsWindows.shown(at: position, count: kickers.count)])
    }
}
