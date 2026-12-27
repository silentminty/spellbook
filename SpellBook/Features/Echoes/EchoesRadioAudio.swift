import AVFoundation
import Foundation

protocol EchoesRadioPlayback: Actor {
    func start(_ files: [EchoesRadioAudio.Source], owner: UUID) throws
    func prepare(_ files: [EchoesRadioAudio.Source], owner: UUID)
    func update(owner: UUID, id: String?, strength: Double, cycle: Int?) -> EchoesRadioAudio.Feedback
    func stop(owner: UUID)
}

/// Local CAF files, playback, and metering stay on this actor. The UI supplies only the dial position.
actor EchoesRadioAudio: EchoesRadioPlayback {
    nonisolated struct Source: Sendable {
        let id: String
        let url: URL
    }

    nonisolated enum Feedback: Sendable {
        /// The loudness, and how far into the sound it is.
        case level(Double, elapsed: TimeInterval)
        case finished
        case interrupted
        case unavailable
    }

    private var owner: UUID?
    private var hiss: AVAudioPlayer?
    private var sources: [String: URL] = [:]
    private var players: [String: AVAudioPlayer] = [:]
    private var current: String?
    private var cycle: Int?
    private var endsAt: ContinuousClock.Instant?
    /// The current sound has played through: tuning away from it doesn't start it again.
    private var playedOut = false

    func start(_ files: [Source], owner: UUID) throws {
        if let existing = self.owner { stop(owner: existing) }
        let hiss = try AVAudioPlayer(data: Self.hissWave())
        hiss.numberOfLoops = -1
        hiss.volume = 0
        loadPlayers(files)
        do {
            try Task.checkCancellation()
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
        } catch {
            sources = [:]
            players = [:]
            throw error
        }
        self.owner = owner
        self.hiss = hiss
    }

    func prepare(_ files: [Source], owner: UUID) {
        guard self.owner == owner else { return }
        loadPlayers(files)
    }

    private func loadPlayers(_ files: [Source]) {
        let ids = Set(files.map(\.id))
        players = players.filter { ids.contains($0.key) }
        sources = sources.filter { ids.contains($0.key) }
        for file in files where sources[file.id] != file.url {
            if Task.isCancelled { return }
            guard let data = try? Data(contentsOf: file.url),
                let player = try? AVAudioPlayer(data: data)
            else { continue }
            player.isMeteringEnabled = true
            players[file.id] = player
            sources[file.id] = file.url
        }
    }

    /// A nil cycle previews the recording under the needle. Each settled play gets a new cycle.
    func update(owner: UUID, id: String?, strength: Double, cycle: Int?) -> Feedback {
        guard self.owner == owner else { return .unavailable }
        let strength = Float(strength)
        let player = id.flatMap { players[$0] }
        if current != id || self.cycle != cycle {
            let continuingIntoStatic = current == id && cycle == nil
            if !continuingIntoStatic { playedOut = false }
            if !continuingIntoStatic, let current { players[current]?.stop() }
            current = id
            self.cycle = cycle
            endsAt = nil
            if let player {
                player.numberOfLoops = cycle == nil ? -1 : EchoesTuning.repeats(duration: player.duration) - 1
                if !continuingIntoStatic {
                    player.currentTime = 0
                    player.prepareToPlay()
                }
            }
        }

        let noise = cycle == nil ? EchoesTuning.hissVolume * (1 - strength) : 0
        hiss?.volume = noise
        if noise > 0, let hiss, !hiss.isPlaying { hiss.play() }
        if noise == 0, hiss?.isPlaying == true { hiss?.pause() }
        guard let player else { return cycle == nil ? .level(0, elapsed: 0) : .unavailable }

        player.volume = strength
        if let endsAt, !player.isPlaying {
            // An interruption can stop the player before the notification reaches the view.
            playedOut = endsAt - .milliseconds(80) <= .now
            return playedOut ? .finished : .interrupted
        }
        if strength > 0, !player.isPlaying, !playedOut {
            guard player.play() else { return .unavailable }
            if cycle != nil {
                let duration = player.duration * Double(player.numberOfLoops + 1)
                endsAt = .now + .seconds(duration)
            }
        }
        guard player.isPlaying else { return .level(0, elapsed: 0) }
        player.updateMeters()
        return .level(
            min(1, 3 * pow(10, Double(player.averagePower(forChannel: 0)) / 20)) * Double(strength),
            elapsed: player.currentTime)
    }

    func stop(owner: UUID) {
        guard self.owner == owner else { return }
        if let current { players[current]?.stop() }
        hiss?.stop()
        self.owner = nil
        hiss = nil
        players = [:]
        sources = [:]
        current = nil
        cycle = nil
        endsAt = nil
        playedOut = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// A loop of band-limited noise with a short taper at the seam.
    private static func hissWave() -> Data {
        let rate = 22_050
        let count = rate * 2
        let fade = rate / 50
        var rng = SeededGenerator(seed: 312)
        var low: Double = 0
        var wave = Data("RIFF".utf8)
        func append<T: FixedWidthInteger>(_ integer: T) {
            var littleEndian = integer.littleEndian
            withUnsafeBytes(of: &littleEndian) { wave.append(contentsOf: $0) }
        }
        append(UInt32(36 + count * 2))
        wave.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(rate))
        append(UInt32(rate * 2))
        append(UInt16(2))
        append(UInt16(16))
        wave.append(contentsOf: "data".utf8)
        append(UInt32(count * 2))
        for frame in 0..<count {
            let white = Double.random(in: -1...1, using: &rng)
            low += (white - low) * 0.6
            let taper = Double(min(frame, count - 1 - frame, fade)) / Double(fade)
            append(Int16(0.3 * low * taper * Double(Int16.max)))
        }
        return wave
    }
}
