import SwiftUI

struct DaydreamStage<Dock: View>: View {
    let photos: [Asset]
    /// The people of this day; their faces stay in view.
    let people: [String]
    let layout: DaydreamLayout
    let active: Bool
    @Binding var panel: Bool
    @Binding var openingMinute: Int?
    @ViewBuilder let dock: () -> Dock

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var player: DaydreamPlayer
    @State private var retry = 0
    @State private var flightAnchor = PhotoFlightAnchor()
    @GestureState private var dragging = false

    init(
        photos: [Asset], people: [String], opening: Int, layout: DaydreamLayout, active: Bool, panel: Binding<Bool>,
        openingMinute: Binding<Int?>, @ViewBuilder dock: @escaping () -> Dock
    ) {
        self.photos = photos
        self.people = people
        self.layout = layout
        self.active = active
        _panel = panel
        _openingMinute = openingMinute
        self.dock = dock
        _player = State(initialValue: DaydreamPlayer(photos: photos, opening: opening))
    }

    private struct Load: Equatable {
        let index: Int
        let retry: Int
        let settled: Bool
    }

    private var photo: Asset { photos[player.index] }

    private var caption: String {
        let place = [photo.city, photo.country].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        let date = LocalClock.string(photo.localDate, .monthLongYear)
        return [place, date].compactMap { $0 }.joined(separator: " · ")
    }

    private var spoken: String {
        let minute = player.track.minutes[player.index]
        let suffix = minute < 720 ? "AM" : "PM"
        return
            "\(DaydreamTrack.time(minute)) \(suffix), \(caption.replacingOccurrences(of: " · ", with: ", ")), \(player.index + 1) of \(photos.count)"
    }

    var body: some View {
        let load = Load(index: player.index, retry: retry, settled: player.resting || player.playing)
        ZStack {
            DaydreamCanvas(layout: layout, player: player, photos: photos, reduced: reduced, away: router.tilePhotoAway)
                .allowsHitTesting(false)
            PhotoFlightAnchorView(anchor: flightAnchor)
                .frame(width: layout.width, height: max(1, layout.photoHeight))
                .position(x: layout.width / 2, y: layout.photoHeight / 2)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            photoControl
            if !panel {
                captionAndPlay
                horizon
            } else {
                Color.black.opacity(0.2).contentShape(Rectangle())
                    .onTapGesture { panel = false }
                    .accessibilityHidden(true)
            }
            bottom
        }
        .frame(width: layout.width, height: layout.size.height)
        .task(id: active ? load : nil) {
            if active {
                await player.load(
                    photos, pipeline: session.pipeline,
                    faces: DaydreamFaces(store: session.people, people: people))
            }
        }
        .task(id: active && player.playing && player.resting) {
            guard active, player.playing, player.resting else { return }
            do {
                try await Task.sleep(for: .seconds(1.3))
                try await player.waitForNext(photos)
            } catch { return }
            guard !Task.isCancelled else { return }
            player.travel(to: player.index + 1, reduced: reduced)
        }
        .onChange(of: player.index, initial: true) { _, index in openingMinute = player.track.minutes[index] }
        .onChange(of: active) { _, visible in if !visible { player.pause() } }
        .onChange(of: panel) { _, expanded in if expanded { player.pause() } }
        .onChange(of: session.daydream.isMaking) { _, making in if making { player.pause() } }
        .onChange(of: dragging) { _, held in if !held { player.finishDrag(reduced: reduced) } }
        .onAppear {
            if let tile = router.daydreamTilePicture { player.begin(with: tile.picture, of: tile.assetID) }
            router.daydreamTilePicture = nil
            aimFlight()
            router.tileFlight?.arrive(at: flightAnchor)
        }
        .onChange(of: layout.size) { aimFlight() }
        .onChange(of: player.picture(of: photo.id).map { ObjectIdentifier($0.image) }) { aimFlight() }
        .onDisappear { player.pause() }
        .debugFlight { openAllPhotos() }
    }

    /// The photo on show flies into its tile, unless two of them are just melting into each other.
    private func openAllPhotos() {
        aimFlight()
        player.pause()
        router.flyToAllPhotos(
            photo, from: flightAnchor, leaving: .blur(thumbhash: photo.thumbhash),
            timeline: session.timeline, reduceMotion: reduced)
    }

    /// Says where the photo on show is, while it rests.
    private func aimFlight() {
        flightAnchor.melt = layout.melt
        flightAnchor.pose =
            player.resting
            ? player.picture(of: photo.id).map {
                PhotoFlightPose(assetID: photo.id, image: $0.image, frame: layout.place($0).photo)
            } : nil
    }

    /// The photo on show returns into the Home tile.
    private func backToTile() {
        aimFlight()
        player.pause()
        router.leave(.impossibleDay, from: flightAnchor, reduceMotion: reduced)
    }

    private func openViewer() {
        player.pause()
        router.openViewer(photos, at: player.index)
    }

    private var photoControl: some View {
        Color.clear
            .frame(width: layout.width, height: layout.horizon - 46)
            .contentShape(Rectangle())
            .onTapGesture {
                openViewer()
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 10)
                    .updating($dragging) { _, state, _ in state = true }
                    .onChanged { drag in player.swipe(-drag.translation.width / (layout.width * 0.85)) }
                    .onEnded { drag in
                        let momentum = (drag.translation.width - drag.predictedEndTranslation.width) / layout.width
                        player.settle(momentum: momentum, reduced: reduced)
                    }
            )
            .accessibilityElement()
            .accessibilityAction { openViewer() }
            .accessibilityLabel(spoken)
            .accessibilityAddTraits([.isButton, .isImage])
            .accessibilityHint("Opens this photo in the viewer")
            .overlay {
                if player.failed == photo.id {
                    Button("Try photo again") { retry += 1 }
                        .buttonStyle(.borderedProminent).frame(minHeight: 44)
                } else if player.picture(of: photo.id) == nil && player.resting {
                    ProgressView().tint(.white).accessibilityLabel("Loading photo").allowsHitTesting(false)
                }
            }
            .position(x: layout.width / 2, y: (layout.horizon - 46) / 2)
    }

    @ViewBuilder private var captionAndPlay: some View {
        Text(caption)
            .font(.system(size: 16, weight: .semibold))
            .shadow(radius: 7)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(width: max(1, layout.width - layout.inset.leading - layout.inset.trailing - 98), alignment: .leading)
            .position(x: layout.width / 2 - 27, y: layout.horizon - 68)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        GlassIconButton(
            systemName: player.playing ? "pause.fill" : "play.fill",
            label: player.playing ? "Pause" : "Play the day"
        ) {
            player.togglePlayback()
        }
        .disabled(photos.count < 2)
        .position(x: layout.width - layout.inset.trailing - 42, y: layout.playY)
    }

    private var horizon: some View {
        Color.clear
            .frame(width: layout.arcWidth + 40, height: 92)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($dragging) { _, state, _ in state = true }
                    .onChanged { value in
                        player.scrub(fraction: (value.location.x - 20) / layout.arcWidth)
                    }
                    .onEnded { _ in player.settle(reduced: reduced) }
            )
            .accessibilityElement()
            .accessibilityLabel("Time of day")
            .accessibilityValue(spoken)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: player.step(1, reduced: reduced)
                case .decrement: player.step(-1, reduced: reduced)
                @unknown default: break
                }
            }
            .position(x: layout.width / 2, y: layout.horizon)
    }

    private var bottom: some View {
        ZStack(alignment: .bottom) {
            HStack {
                BackOrb(action: backToTile)
                Spacer()
                TimelineOrb(label: "All photos") {
                    openAllPhotos()
                }
            }
            .padding(.horizontal, 16)
            dock()
        }
        .padding(.leading, layout.inset.leading)
        .padding(.trailing, layout.inset.trailing)
        .padding(.bottom, layout.inset.bottom + 8)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }
}
