import SwiftUI
import AVFoundation

@Observable final class VideoController {
    let player = AVPlayer()
    private(set) var isPlaying = false
    private(set) var progress: Double = 0
    private(set) var duration: Double = 0
    var muted = true { didSet { player.isMuted = muted } }
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var loading: Task<Void, Never>?
    /// Whether playback starts over at the end. `load(_:loop:)` sets it; it can change while an item is loaded.
    var loop = false

    init() {
        player.isMuted = true
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main
        ) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, let item = self.player.currentItem else { return }
                let d = item.duration.seconds
                if d.isFinite, d > 0 { self.duration = d; self.progress = t.seconds / d }
                self.isPlaying = self.player.rate > 0
            }
        }
    }

    func load(_ item: AVPlayerItem, loop: Bool = false) {
        self.loop = loop
        player.replaceCurrentItem(with: item)
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.loop { self.player.seek(to: .zero); self.player.play() } else { self.isPlaying = false }
            }
        }
    }

    /// Loads a video by its asset ID. One that is only on this phone comes a moment later and then plays if it should.
    func load(_ id: String, client: ImmichClient) {
        guard let phoneID = Asset.phoneIdentifier(in: id) else {
            return load(VideoPlayerFactory.item(for: client.videoURL(id), client: client))
        }
        loading = Task {
            guard let video = await PhoneMedia.video(phoneID), !Task.isCancelled else { return }
            load(AVPlayerItem(asset: video.asset), loop: loop)
            if isPlaying { player.play() }
        }
    }

    func play() { player.play(); isPlaying = true }
    /// Plays with sound from `seconds` in, even with the silent switch on: the sound was asked for.
    func playWithSound(from seconds: TimeInterval) {
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .default)
        try? audio.setActive(true)
        muted = false
        player.seek(
            to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        play()
    }
    func pause() { player.pause(); isPlaying = false }
    func toggle() { isPlaying ? pause() : play() }
    func seek(_ f: Double) {
        guard duration > 0 else { return }
        player.seek(
            to: CMTime(seconds: f * duration, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        progress = f
    }

    func stop() {
        loading?.cancel()
        player.pause()
        player.replaceCurrentItem(with: nil)
        isPlaying = false
    }

    isolated deinit {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }
}

struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    var gravity: AVLayerVideoGravity = .resizeAspect

    func makeUIView(context: Context) -> PlayerUIView {
        let v = PlayerUIView()
        v.playerLayer.player = player
        v.playerLayer.videoGravity = gravity
        return v
    }
    func updateUIView(_ v: PlayerUIView, context: Context) {
        v.playerLayer.player = player
        v.playerLayer.videoGravity = gravity
    }

    final class PlayerUIView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

/// Video page: inline controls (play/pause, scrubber, mute). Auto-plays muted
/// only when Reduce Motion is off.
struct VideoPage: View {
    let asset: Asset
    let isCurrent: Bool
    var showControls: Bool
    /// Fits the video into the viewer's photo frame.
    var framing: FramedMedia
    /// Distance of the controls from the bottom edge.
    var controlsBottom: CGFloat = 210
    /// Start here with the sound on, instead of at the beginning, muted.
    var soundStart: TimeInterval?
    /// The photo's spells are out: playback pauses, and goes on when they are put away.
    var rests = false
    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var video = VideoController()
    @State private var loaded = false
    @State private var scrubbing = false
    @State private var playsAfterRest = false

    var body: some View {
        ZStack {
            ZStack {
                AssetImage(id: asset.id, thumbhash: asset.thumbhash, size: .preview, contentMode: .fit)
                    .opacity(video.progress > 0 ? 0 : 1)
                PlayerLayerView(player: video.player)
                    .opacity(loaded ? 1 : 0)
            }
            .modifier(framing)
            VStack {
                Spacer()
                if showControls {
                    controls.padding(.horizontal, 16).padding(.bottom, controlsBottom).transition(.opacity)
                }
            }
        }
        .onChange(of: isCurrent, initial: true) { _, cur in
            if cur {
                if !loaded {
                    video.load(asset.id, client: session.client)
                    loaded = true
                }
                if rests {
                    playsAfterRest = !reduceMotion
                } else if let soundStart {
                    video.playWithSound(from: soundStart)
                } else if !reduceMotion {
                    video.play()
                }
            } else {
                video.pause()
            }
        }
        .onChange(of: rests) {
            guard isCurrent else { return }
            if rests {
                playsAfterRest = video.isPlaying
                video.pause()
            } else if playsAfterRest {
                video.play()
            }
        }
        .onDisappear {
            video.stop(); loaded = false
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(asset.accessibilityLabel)
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button {
                video.toggle()
            } label: {
                Image(systemName: video.isPlaying ? "pause.fill" : "play.fill").font(.title3).frame(
                    width: 44, height: 44)
            }
            .accessibilityLabel(video.isPlaying ? "Pause" : "Play")
            .keyboardShortcut(.space, modifiers: [])
            Slider(value: Binding(get: { video.progress }, set: { video.seek($0) }), in: 0...1) { editing in
                scrubbing = editing
                if editing { video.pause() }
            }
            .tint(.white)
            .accessibilityLabel("Playback position")
            Text(LocalClock.duration(ms: Int(video.progress * video.duration * 1000)))
                .font(.caption.monospacedDigit().weight(.semibold))
                .frame(minWidth: 40)
            Button {
                video.muted.toggle()
            } label: {
                Image(systemName: video.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(
                    width: 44, height: 44)
            }
            .accessibilityLabel(video.muted ? "Unmute" : "Mute")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .glassCapsule(fill: 0.14)
    }
}

/// Live Photo: press and hold to play the motion video over the still.
/// A Live Photo's motion over its photo. Touch and hold (`playing`) plays it with sound, looping. With
/// `playsOnArrival` (the Viewer's Live playback setting), it plays once, muted, when the page lands, then settles
/// on the photo; it stops when that turns off (another page, the setting, Reduce Motion).
struct LivePhotoOverlay: View {
    let videoId: String
    @Binding var playing: Bool
    var playsOnArrival = false
    /// The arrival play has sound (the photo was opened to hear it).
    var soundOnArrival = false
    /// True while the arrival play is running, for the LIVE badge.
    var arrivalPlaying: Binding<Bool> = .constant(false)
    @Environment(Session.self) private var session
    @State private var video = VideoController()
    @State private var loaded = false
    @State private var once = false

    private var playingOnce: Bool { once && video.isPlaying }

    var body: some View {
        let shown = (playing || playingOnce) && video.progress > 0
        PlayerLayerView(player: video.player)
            .opacity(shown ? 1 : 0)
            .animation(.easeInOut(duration: 0.2), value: shown)
            .allowsHitTesting(false)
            .onChange(of: playing) { _, p in
                if p {
                    once = false
                    loadIfNeeded()
                    video.loop = true
                    video.muted = false
                    video.seek(0)
                    video.play()
                    Haptics.tap()
                } else {
                    video.pause()
                }
            }
            .task(id: playsOnArrival) {
                guard playsOnArrival else {
                    if once { video.pause(); once = false }
                    return
                }
                // Let the page settle before the motion starts.
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled, playsOnArrival, !playing else { return }
                loadIfNeeded()
                video.loop = false
                once = true
                if soundOnArrival {
                    video.playWithSound(from: 0)
                } else {
                    video.muted = true
                    video.seek(0)
                    video.play()
                }
            }
            .onChange(of: playingOnce) { _, now in arrivalPlaying.wrappedValue = now }
            .onDisappear {
                video.stop()
                arrivalPlaying.wrappedValue = false
            }
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        video.load(videoId, client: session.client)
        loaded = true
    }
}
