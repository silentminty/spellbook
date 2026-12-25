import SwiftUI

/// The Trips spell, showing the trip that ended last: its pop-up map, turning slowly as if on a stand, with some
/// of the days standing on it. Opens the trip's page.
struct LastTripCard: View {
    let size: SpellTileSize
    let story: TripStory.Saved
    let scene: TripScene
    let today: Date

    @Environment(Router.self) private var router
    @Environment(\.castSpell) private var cast
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var onScreen = false

    private var line: String { SpellSubtitle.tripLine(story, today: today) }
    /// The photo that fills the small tile: the cover of the day with the most photos.
    private var photo: Asset? { story.days.filter { $0.cover != nil }.max { $0.assets.count < $1.assets.count }?.cover }
    private var turns: Bool { onScreen && scenePhase == .active && router.viewer == nil && !reduceMotion }

    var body: some View {
        Button {
            cast(.lastTrip)
        } label: {
            SpellCardShell(size: size, glass: size != .small || photo == nil) {
                switch size {
                case .large:
                    map(width: 236, days: 4)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                        .offset(y: -10)
                        // The title stays readable where the paper reaches under it.
                        .overlay {
                            LinearGradient(
                                stops: [
                                    .init(color: .black.opacity(0.75), location: 0),
                                    .init(color: .clear, location: 0.62),
                                ],
                                startPoint: .bottomLeading, endPoint: .topTrailing)
                        }
                        .overlay(alignment: .bottomLeading) {
                            titleBlock(.title3).padding(.leading, 18).padding(.bottom, 16)
                        }
                case .wide:
                    // The map takes what the title leaves, which isn't much on a narrow iPad tile.
                    GeometryReader { g in
                        map(width: min(170, max(90, g.size.width - 148)), days: 3)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                            .padding(.trailing, 8)
                            .offset(y: 6)
                    }
                    .overlay(alignment: .leading) { titleBlock(.headline).padding(.leading, 18) }
                case .small:
                    Group {
                        if let photo {
                            AssetImage(id: photo.id, thumbhash: photo.thumbhash, size: .preview, progressive: true)
                                .overlay { SpellPhotoShade() }
                        } else {
                            map(width: 142, days: 2)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .overlay(alignment: .bottomLeading) {
                        titleBlock(.subheadline).padding(.horizontal, 14).padding(.bottom, 12)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(SpellID.lastTrip.title): \(line), \(SpellSubtitle.photoCount(story.photoCount))")
        .accessibilityHint("Opens your trips")
        .accessibilityAddTraits(.isButton)
        .onScrollVisibilityChange(threshold: 0.2) { onScreen = $0 }
        .onDisappear { onScreen = false }
    }

    private func map(width: CGFloat, days: Int) -> some View {
        let shown = scene.busiest(days)
        return RestingTimeline(minimumInterval: 1.0 / 30, paused: !turns) { time in
            let swing = reduceMotion ? 0 : 12 * sin(time * 0.6)
            TripBoardView(
                scene: scene, width: width, degrees: 8 + swing, shown: shown, pinScale: size == .large ? 0.85 : 1.1)
        }
    }

    private func titleBlock(_ titleFont: Font) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(line).tabular()
            } icon: {
                Image(systemName: SpellLore.emblem(.lastTrip))
            }
            .labelStyle(SpellKickerLabelStyle())
            .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            .lineLimit(1).minimumScaleFactor(0.8)
            Text(SpellID.lastTrip.title).font(titleFont.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.8)
            if size == .large {
                Text(SpellSubtitle.photoCount(story.photoCount)).font(.footnote).foregroundStyle(Tokens.textSecondary)
                    .tabular()
            }
        }
        .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
    }
}

/// The tile before the first trip: a blank map waiting for a photo. Opens Add a trip.
struct EmptyTripCard: View {
    let size: SpellTileSize
    /// Trips the app can suggest.
    let choices: Int
    @Environment(\.castSpell) private var cast

    var body: some View {
        Button {
            cast(.lastTrip)
        } label: {
            SpellCardShell(size: size) {
                switch size {
                case .large:
                    BlankTripSheet(width: 226)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                        .offset(y: -10)
                        .overlay {
                            LinearGradient(
                                stops: [
                                    .init(color: .black.opacity(0.75), location: 0),
                                    .init(color: .clear, location: 0.62),
                                ],
                                startPoint: .bottomLeading, endPoint: .topTrailing)
                        }
                        .overlay(alignment: .bottomLeading) {
                            titleBlock(.title3).padding(.leading, 18).padding(.bottom, 16)
                        }
                case .wide:
                    GeometryReader { g in
                        BlankTripSheet(width: min(136, max(80, g.size.width - 190)))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                            .padding(.trailing, 8)
                            .offset(y: 6)
                    }
                    .overlay(alignment: .leading) { titleBlock(.headline).padding(.leading, 18) }
                case .small:
                    BlankTripSheet(width: 140)
                        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .overlay(alignment: .bottomLeading) {
                            titleBlock(.subheadline).padding(.horizontal, 14).padding(.bottom, 12)
                        }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(SpellID.lastTrip.title): add your first trip")
        .accessibilityAddTraits(.isButton)
    }

    private func titleBlock(_ titleFont: Font) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("No trips yet", systemImage: SpellLore.emblem(.lastTrip))
                .labelStyle(SpellKickerLabelStyle())
                .font(.footnote.weight(.semibold)).foregroundStyle(Tokens.textSecondary)
            Text("Add your first trip").font(titleFont.weight(.heavy)).tracking(-0.4).foregroundStyle(.white)
            if size == .large, choices > 0 {
                Text("\(choices) \(choices == 1 ? "place" : "places") to choose from")
                    .font(.footnote).foregroundStyle(Tokens.textSecondary).tabular()
            }
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
    }
}
