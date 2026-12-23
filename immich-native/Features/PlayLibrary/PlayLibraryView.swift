import SwiftUI
import AVFoundation

/// Low-latency playback for preloaded clips: one player node per key, mixed.
final class ClipEngine {
    private let engine = AVAudioEngine()
    private var nodes: [String: AVAudioPlayerNode] = [:]
    private(set) var level: Float = 0
    var onLevel: ((Float) -> Void)?

    init() {
        Task.detached(priority: .userInitiated) {
            let s = AVAudioSession.sharedInstance()
            try? s.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try? s.setPreferredIOBufferDuration(0.005)
            try? s.setActive(true)
        }
        let mixer = engine.mainMixerNode
        mixer.installTap(onBus: 0, bufferSize: 512, format: mixer.outputFormat(forBus: 0), block: Self.tapBlock { [weak self] rms in
            self?.level = rms
            self?.onLevel?(rms)
        })
    }

    /// Built outside the main actor: the tap runs on the audio thread.
    nonisolated private static func tapBlock(_ deliver: @escaping @MainActor (Float) -> Void) -> AVAudioNodeTapBlock {
        { buf, _ in
            guard let ch = buf.floatChannelData?[0] else { return }
            let n = Int(buf.frameLength)
            var sum: Float = 0
            for i in 0..<n { sum += ch[i] * ch[i] }
            let rms = sqrt(sum / Float(max(1, n)))
            Task { @MainActor in deliver(rms) }
        }
    }

    func prepare(_ id: String) {
        guard nodes[id] == nil else { return }
        let n = AVAudioPlayerNode()
        engine.attach(n)
        engine.connect(n, to: engine.mainMixerNode, format: AudioClipFinder.format)
        nodes[id] = n
        if !engine.isRunning { try? engine.start() }
    }

    func play(_ id: String, _ buffer: AVAudioPCMBuffer) {
        prepare(id)
        guard let n = nodes[id] else { return }
        if !engine.isRunning { try? engine.start() }
        n.stop()
        n.scheduleBuffer(buffer, at: nil, options: [.interrupts])
        n.play()
    }

    func stopAll() {
        nodes.values.forEach { $0.stop() }
        engine.stop()
    }
}

@Observable final class PlayModel {
    struct Key: Identifiable {
        let id: String           // asset id
        let asset: Asset
        var label: String
        var buffer: AVAudioPCMBuffer?
        var state: State = .loading
        enum State { case loading, ready, silent }
    }

    var keys: [Key] = []
    var playing: Set<String> = []
    var floating: [String] = []        // asset ids floating on the stage
    var levels: [Float] = Array(repeating: 0, count: 16)
    var status = "Finding videos with sound…"
    private var lastTap: (id: String, at: Date)?
    let engine = ClipEngine()
    private let session: Session
    private var started = false

    init(session: Session) {
        self.session = session
        engine.onLevel = { [weak self] l in
            guard let self else { return }
            levels.removeFirst()
            levels.append(l)
        }
    }

    func start(count: Int) async {
        guard !started else { return }
        started = true
        await session.timeline.loadList()
        for b in session.timeline.buckets.prefix(6) { await session.timeline.load(b) }
        let recent = session.timeline.loadedAssets.prefix(1500)
        // Keys keep their positions for the session.
        var ids = session.playKeyIDs
        let candidates = recent.filter { ($0.isVideo && ($0.durationMs ?? 0) <= 120_000) || $0.isLivePhoto }
            .filter { AudioClipFinder.cachedHasAudio($0.id) != false }
        if ids.isEmpty {
            // Mix videos and Live Photos, newest first.
            ids = Array(candidates.prefix(count * 3).map(\.id))
        }
        let byID = Dictionary(recent.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var pool = ids.compactMap { byID[$0] }
        var chosen: [Key] = []
        status = pool.isEmpty ? "No recent videos or Live Photos" : "Listening for sound…"
        while chosen.count < count, !pool.isEmpty {
            let a = pool.removeFirst()
            var key = Key(id: a.id, asset: a, label: await label(for: a))
            keys = chosen + [key]
            if let buf = await clip(for: a) {
                key.buffer = buf
                key.state = .ready
                engine.prepare(a.id)
                chosen.append(key)
            }
            keys = chosen
        }
        session.playKeyIDs = chosen.map(\.id)
        status = chosen.isEmpty ? "None of your recent videos have sound" : "Tap a key. Tap two for a chord."
    }

    private func clip(for a: Asset) async -> AVAudioPCMBuffer? {
        let videoId = a.isVideo ? a.id : (a.livePhotoVideoId ?? a.id)
        guard let file = try? await AudioClipFinder.localFile(videoId: videoId, client: session.client) else { return nil }
        let buf = await AudioClipFinder.loudestClip(file: file)
        AudioClipFinder.setHasAudio(a.id, buf != nil)
        return buf
    }

    /// Key label: main person, else city, else date. Renames are stored locally.
    private func label(for a: Asset) async -> String {
        if let custom = UserDefaults.standard.string(forKey: SyncPreferences.playLabelPrefix + a.id) { return custom }
        if let d = try? await session.client.asset(a.id), let p = d.people?.first(where: { !$0.name.isEmpty }) { return p.name }
        if let c = a.city { return c }
        return LocalClock.string(a.localDate, .dayMonth)
    }

    func rename(_ id: String, _ name: String) {
        let t = name.trimmingCharacters(in: .whitespaces)
        guard let i = keys.firstIndex(where: { $0.id == id }) else { return }
        let key = SyncPreferences.playLabelPrefix + id
        if t.isEmpty { UserDefaults.standard.removeObject(forKey: key) } else { UserDefaults.standard.set(t, forKey: key) }
        session.sync?.changed()
        keys[i].label = t.isEmpty ? keys[i].label : t
    }

    func tap(_ key: Key) {
        guard let buf = key.buffer else { return }
        engine.play(key.id, buf)
        Haptics.tap()
        let now = Date()
        let chord = (lastTap.map { now.timeIntervalSince($0.at) < 0.6 && $0.id != key.id } ?? false) || !playing.isEmpty
        withAnimation(Motion.spring) {
            if chord {
                if !floating.contains(key.id) { floating.append(key.id) }
                floating = Array(floating.suffix(2))
            } else {
                floating = [key.id]
            }
            playing.insert(key.id)
        }
        lastTap = (key.id, now)
        let dur = Double(buf.frameLength) / AudioClipFinder.sampleRate
        Task {
            try? await Task.sleep(for: .seconds(dur))
            withAnimation(Motion.spring) {
                playing.remove(key.id)
                if playing.isEmpty { floating.removeAll() }
            }
        }
    }
}

/// 5.10 Play your library.
struct PlayLibraryView: View {
    @Environment(Session.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var model: PlayModel?
    @State private var renaming: String?
    @State private var newName = ""

    private var columns: Int { hSize == .regular ? 4 : 3 }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            RadialGradient(colors: [session.ambient.accent.opacity(0.25), .clear], center: .top, startRadius: 10, endRadius: 500).ignoresSafeArea()
            if let model { content(model) }
        }
        .toolbarBackground(.hidden, for: .navigationBar)
        .task {
            if model == nil { model = PlayModel(session: session) }
            await model?.start(count: columns * 3)
        }
        .onDisappear { model?.engine.stopAll() }
        .alert("Rename key", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Save") { if let r = renaming { model?.rename(r, newName) }; renaming = nil }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
    }

    private func content(_ model: PlayModel) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Play your library").titleStyle(hSize == .regular ? 60 : 48)
                Text(model.status).font(.subheadline.weight(.medium)).foregroundStyle(Tokens.textSecondary)
            }
            stage(model).frame(maxHeight: .infinity)
            keyGrid(model)
        }
        .padding(hSize == .regular ? 28 : 18)
        .padding(.bottom, hSize == .regular ? 8 : 24)
    }

    // MARK: Stage — floating cards with ripple rings and a live equalizer.

    private func stage(_ model: PlayModel) -> some View {
        ZStack {
            if model.floating.isEmpty {
                Text(model.keys.isEmpty ? "" : "♪").font(.system(size: 1)).opacity(0)
            }
            HStack(spacing: model.floating.count > 1 ? -30 : 0) {
                ForEach(Array(model.floating.enumerated()), id: \.element) { i, id in
                    if let key = model.keys.first(where: { $0.id == id }) {
                        ZStack {
                            Ripple(color: session.ambient.accent, rings: 3, period: 1.6).frame(width: 260, height: 260)
                            AssetImage(id: key.asset.id, thumbhash: key.asset.thumbhash, size: .preview)
                                .frame(width: 150, height: 190)
                                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.4), lineWidth: 1))
                                .shadow(color: session.ambient.accent.opacity(0.6), radius: 24)
                                .rotationEffect(.degrees(model.floating.count > 1 ? (i == 0 ? -8 : 8) : 0))
                                .bob(amplitude: 8, period: 3, phase: Double(i) * 0.4)
                                .onTapGesture { router.openViewer([key.asset], at: 0) }
                                .accessibilityLabel("\(key.label), open the recording")
                                .accessibilityAddTraits(.isButton)
                        }
                        .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.6)), removal: .opacity.combined(with: .scale(scale: 1.1))))
                    }
                }
            }
            VStack {
                Spacer()
                Equalizer(levels: model.levels, active: !model.playing.isEmpty).frame(height: 40)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Keys

    private func keyGrid(_ model: PlayModel) -> some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 12), count: columns)
        return LazyVGrid(columns: cols, spacing: 12) {
            ForEach(0..<(columns * 3), id: \.self) { i in
                if let key = model.keys[safe: i] {
                    KeyView(key: key, playing: model.playing.contains(key.id)) { model.tap(key) }
                        .contextMenu {
                            Button { renaming = key.id; newName = key.label } label: { Label("Rename", systemImage: "pencil") }
                            Button { router.openViewer([key.asset], at: 0) } label: { Label("Open recording", systemImage: "play.rectangle") }
                        }
                        .rise(delay: Motion.stagger(i, step: 0.05))
                } else {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Color.white.opacity(0.04))
                        .overlay(ProgressView().tint(.white.opacity(0.4)).opacity(i == model.keys.count ? 1 : 0))
                        .frame(height: 96)
                        .accessibilityHidden(true)
                }
            }
        }
    }
}

struct KeyView: View {
    let key: PlayModel.Key
    let playing: Bool
    let onTap: () -> Void
    @Environment(Session.self) private var session

    var body: some View {
        Button(action: onTap) {
            ZStack(alignment: .bottomLeading) {
                AssetImage(id: key.asset.id, thumbhash: key.asset.thumbhash)
                    .opacity(playing ? 0.75 : 0.28)
                LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 2) {
                    Image(systemName: key.asset.isVideo ? "waveform" : "livephoto").font(.caption.weight(.bold))
                    Text(key.label).font(.subheadline.weight(.heavy)).lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(10)
            }
            .frame(height: 96)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(playing ? session.ambient.accent : Color.white.opacity(0.2), lineWidth: playing ? 2 : 1))
            .shadow(color: session.ambient.accent.opacity(playing ? 0.9 : 0.15), radius: playing ? 22 : 8)
            .scaleEffect(playing ? 0.96 : 1)
            .animation(Motion.snappy, value: playing)
        }
        .buttonStyle(.plain)
        .disabled(key.state != .ready)
        .accessibilityLabel("Key, \(key.label)")
        .accessibilityHint("Plays a short sound from this recording")
    }
}

struct Equalizer: View {
    let levels: [Float]
    let active: Bool
    @Environment(Session.self) private var session

    var body: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(levels.enumerated()), id: \.offset) { _, l in
                Capsule().fill(session.ambient.accent.opacity(active ? 0.9 : 0.25))
                    .frame(width: 6, height: max(4, CGFloat(min(1, l * 6)) * 40))
            }
        }
        .animation(.linear(duration: 0.08), value: levels)
        .accessibilityHidden(true)
    }
}
