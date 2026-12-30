import SwiftUI

struct DaydreamStage<Dock: View>: View {
    let photos: [Asset]
    /// The people of this day; their faces stay in view.
    let people: [String]
    let layout: DaydreamLayout
    let active: Bool
    /// A name is being typed, so space and the arrows belong to the text.
    let typing: Bool
    @Binding var panel: Bool
    @Binding var openingMinute: Int?
    @ViewBuilder let dock: () -> Dock

    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var player: DaydreamPlayer
    @State private var retry = 0
    @State private var flightAnchor = PhotoFlightAnchor()
    @State private var grip: Grip?
    @GestureState private var dragging = false

    init(
        photos: [Asset], people: [String], opening: Int, layout: DaydreamLayout, active: Bool,
        typing: Bool, panel: Binding<Bool>,
        openingMinute: Binding<Int?>, @ViewBuilder dock: @escaping () -> Dock
    ) {
        self.photos = photos
        self.people = people
        self.layout = layout
        self.active = active
        self.typing = typing
        _panel = panel
        _openingMinute = openingMinute
        self.dock = dock
        _player = State(initialValue: DaydreamPlayer(photos: photos, opening: opening))
    }

    /// A touch on the sun's path. It can still turn out to be a tap.
    private struct Grip {
        let onSun: Bool
        let wasPlaying: Bool
        /// From the finger to the middle of the sun, so grabbing it doesn't move it.
        let offset: CGFloat
        var moved = false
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
                captionLine
                horizon
                playButton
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
        .onChange(of: dragging) { _, held in
            if !held {
                grip = nil
                player.finishDrag(reduced: reduced)
            }
        }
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
        .background { keys }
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

    private var captionLine: some View {
        let width = max(1, layout.width - layout.textLeft - layout.inset.trailing - 22)
        return Text(caption)
            .font(.system(size: 16, weight: .semibold))
            .shadow(radius: 7)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(width: width, alignment: .leading)
            .position(x: layout.textLeft + width / 2, y: layout.horizon - 68)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// The sun, for VoiceOver and Voice Control. Touches go to its path, which can tell a tap from a drag.
    @ViewBuilder private var playButton: some View {
        if photos.count > 1 {
            Color.clear
                .frame(width: Tokens.tapTarget, height: Tokens.tapTarget)
                .accessibilityElement()
                .accessibilityLabel(player.playing ? "Pause" : "Play the day")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { togglePlay() }
                .position(layout.sun(at: Double(player.track.minutes[player.index])))
                .allowsHitTesting(false)
        }
    }

    private var keys: some View {
        Group {
            Button("Play or pause") { togglePlay() }.keyboardShortcut(.space, modifiers: [])
            Button("Next photo") { player.step(1, reduced: reduced) }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("Previous photo") { player.step(-1, reduced: reduced) }.keyboardShortcut(.leftArrow, modifiers: [])
        }
        .disabled(!active || typing || panel)
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func togglePlay() {
        if player.playing {
            // Between two photos it glides to the nearest one.
            player.stop()
            player.settle(reduced: reduced)
        } else {
            player.togglePlayback()
        }
        Haptics.tick()
    }

    private func touchPath(_ drag: DragGesture.Value) {
        let edge = layout.left - 20
        if grip == nil {
            let minute =
                reduced ? Double(player.track.minutes[player.index]) : player.track.minute(at: player.position)
            let sun = layout.sun(at: minute)
            let dx = sun.x - edge - drag.startLocation.x
            let dy = sun.y - layout.horizon + 46 - drag.startLocation.y
            let onSun = hypot(dx, dy) <= 28
            grip = Grip(onSun: onSun, wasPlaying: player.playing, offset: onSun ? dx : 0)
        }
        guard var held = grip else { return }
        // On the sun, or while the day plays, a touch that stays put is a tap.
        if (held.onSun || held.wasPlaying) && !held.moved {
            guard hypot(drag.translation.width, drag.translation.height) > 8 else { return }
        }
        held.moved = true
        grip = held
        player.scrub(fraction: (drag.location.x + held.offset - 20) / layout.arcWidth)
    }

    private func leavePath() {
        let held = grip
        grip = nil
        if let held, !held.moved {
            // The day can have ended under the finger. That tap meant Pause, so it doesn't start again.
            if player.playing || !held.wasPlaying { togglePlay() }
        } else {
            player.settle(reduced: reduced)
        }
    }

    private var horizon: some View {
        Color.clear
            .frame(width: layout.arcWidth + 40, height: 92)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($dragging) { _, state, _ in state = true }
                    .onChanged { touchPath($0) }
                    .onEnded { _ in leavePath() }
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
