import Foundation
import Observation
import SwiftUI

@Observable @MainActor final class EchoesRadio {
    private(set) var dial = EchoesTuning.Dial(clips: [], day: .now)
    private(set) var position = EchoesTuning.position(of: .now)
    private(set) var level = 0.0
    private(set) var isListening = false
    private(set) var isPreparing = false
    private(set) var playbackFailed = false

    var station: EchoesTuning.Station? { index.map { dial.stations[$0] } }
    var strength: Double { index.map { dial.strength(at: position, for: $0) } ?? 0 }
    var isTuning: Bool { finger != nil || run != nil }

    private var index: Int? { dial.nearest(to: position) }
    private var finger: (drag: EchoesTuning.Drag, began: ContinuousClock.Instant)?
    /// Where the last swipe is still running to.
    @ObservationIgnored private var swipeTarget: Double?
    private var run: Task<Void, Never>?
    @ObservationIgnored private let audio: any EchoesRadioPlayback
    @ObservationIgnored private var pendingLineup: (clips: [EchoesRules.Clip], day: Date)?
    @ObservationIgnored private var playback: Task<Void, Never>?
    @ObservationIgnored private var owner: UUID?
    @ObservationIgnored private var cycle = 0
    @ObservationIgnored private var lastTick: ContinuousClock.Instant?
    @ObservationIgnored private var reduceMotion = false
    /// How far into its sound a station got. Kept through a pause, gone once another sound has played.
    @ObservationIgnored private var heard: (id: String, elapsed: TimeInterval)?
    @ObservationIgnored private var stopping: Task<Void, Never>?

    init(audio: any EchoesRadioPlayback = EchoesRadioAudio()) {
        self.audio = audio
    }

    func update(clips: [EchoesRules.Clip], day: Date, startingAt id: String? = nil) {
        let playable = EchoesTuning.playable(clips)
        let previous = station
        let survives = playable.contains { $0.fileID == previous?.clip.fileID }
        if isTuning, survives {
            pendingLineup = (playable, day)
            return
        }
        pendingLineup = nil
        if !survives, owner != nil || isTuning { stop() }
        let preferred = id ?? previous?.id
        let next = EchoesTuning.Dial(clips: playable, day: day, keeping: preferred)
        guard dial != next || id != nil else { return }
        dial = next
        let landing =
            next.stations.first { $0.id == preferred }
            ?? previous.flatMap { old in next.nearest(to: old.position).map { next.stations[$0] } }
            ?? next.stations.last
        if let landing { position = landing.position }
    }

    private func applyPendingLineup() {
        if let pendingLineup {
            update(clips: pendingLineup.clips, day: pendingLineup.day)
        }
    }

    func setReduceMotion(_ reduceMotion: Bool) {
        guard reduceMotion != self.reduceMotion else { return }
        self.reduceMotion = reduceMotion
        if reduceMotion, isTuning, let index { arrive(at: index, haptic: false) }
    }

    func clearError() { playbackFailed = false }

    func listen(fileURL: @escaping (EchoesRules.Clip) -> URL) {
        guard owner == nil, station != nil else { return }
        let initial = dial
        func sources(_ dial: EchoesTuning.Dial) -> [EchoesRadioAudio.Source] {
            dial.stations.map { EchoesRadioAudio.Source(id: $0.id, url: fileURL($0.clip)) }
        }
        let token = UUID()
        owner = token
        isPreparing = true
        playback = Task { [weak self, audio] in
            do {
                try await audio.start(sources(initial), owner: token)
            } catch {
                if !Task.isCancelled { self?.fail() }
                return
            }
            guard !Task.isCancelled, self?.owner == token else {
                await audio.stop(owner: token)
                return
            }
            self?.isPreparing = false
            self?.isListening = true
            var prepared = initial
            while !Task.isCancelled {
                guard let self else { break }
                if dial != prepared {
                    prepared = dial
                    await audio.prepare(sources(prepared), owner: token)
                    guard !Task.isCancelled, owner == token else { return }
                    if dial != prepared { continue }
                }
                let tuning = audioPosition()
                let feedback = await audio.update(
                    owner: token, id: tuning.id, strength: tuning.strength, cycle: tuning.cycle)
                guard !Task.isCancelled, owner == token else { return }
                switch feedback {
                case .level(let value, let elapsed):
                    level = 0.65 * level + 0.35 * value
                    heard = tuning.id.map { ($0, elapsed) }
                case .finished:
                    if audioPosition().cycle == tuning.cycle { step() }
                case .interrupted:
                    stop()
                    return
                case .unavailable:
                    fail()
                    return
                }
                do { try await Task.sleep(for: .milliseconds(24)) } catch { return }
            }
            await audio.stop(owner: token)
        }
    }

    private func audioPosition() -> (id: String?, strength: Double, cycle: Int?) {
        (station?.id, strength, isTuning ? nil : cycle)
    }

    private func fail() {
        stop()
        playbackFailed = true
    }

    func stop() {
        settleMotion()
        level = 0
        isPreparing = false
        isListening = false
        playback?.cancel()
        playback = nil
        if let owner {
            self.owner = nil
            stopping = Task { [audio] in await audio.stop(owner: owner) }
        }
        applyPendingLineup()
    }

    /// Stops, and waits until the audio session is free for another player.
    func stopAndWait() async {
        stop()
        await stopping?.value
    }

    /// Where in its recording a station's sound is now: the start of the sound when it hasn't been playing.
    func recordingTime(of station: EchoesTuning.Station) -> TimeInterval {
        let elapsed = heard?.id == station.id ? heard?.elapsed ?? 0 : 0
        return station.clip.moment.start + min(elapsed, station.clip.moment.duration)
    }

    private func settleMotion() {
        run?.cancel()
        run = nil
        finger = nil
        swipeTarget = nil
        if let index { position = dial.stations[index].position }
    }

    func step(direction: Int = 1) {
        guard let index, let next = dial.next(from: index, direction: direction) else { return }
        move(to: next)
    }

    func drag(_ horizontal: Double) {
        guard dial.stations.count > 1 else { return }
        if finger == nil {
            finger = (EchoesTuning.Drag(at: position, passing: swipeTarget), .now)
            run?.cancel()
            run = nil
            swipeTarget = nil
        }
        guard var finger else { return }
        let wasResting = finger.drag.resting, old = finger.drag.position
        finger.drag.move(to: -horizontal / EchoesTuning.yearWidth, quick: isSwipe(finger.began), on: dial)
        self.finger = finger
        if !reduceMotion { turn(to: finger.drag.position) }
        if finger.drag.resting, !wasResting || finger.drag.position != old { Haptics.firmTap() }
    }

    func endDrag(_ horizontal: Double, predicted: Double) {
        guard finger != nil else { return }
        drag(horizontal)
        guard let finger,
            let index = finger.drag.landing(
                carry: (horizontal - predicted) / EchoesTuning.yearWidth,
                quick: isSwipe(finger.began), on: dial)
        else { return }
        move(to: index, dragged: true)
    }

    private func isSwipe(_ began: ContinuousClock.Instant) -> Bool {
        began.duration(to: .now) < EchoesTuning.Drag.swipe
    }

    func cancelDrag() {
        if finger != nil, let index { move(to: index, dragged: true) }
    }

    private func move(to index: Int, dragged: Bool = false) {
        run?.cancel()
        run = nil
        finger = nil
        swipeTarget = nil
        let start = position
        let end = dial.stations[index].position
        if reduceMotion || abs(end - start) < 0.0001 {
            withAnimation(reduceMotion ? .easeInOut(duration: 0.25) : nil) {
                arrive(at: index, haptic: end != start)
            }
            return
        }

        if dragged { swipeTarget = end }
        let duration =
            dragged ? min(0.6, 0.22 + 0.12 * abs(end - start)) : EchoesTuning.runSeconds(distance: end - start)
        run = Task { [weak self] in
            let began = ContinuousClock.now
            while !Task.isCancelled {
                let elapsed = began.duration(to: .now).seconds
                if elapsed >= duration { break }
                self?.turn(to: start + (end - start) * EchoesTuning.eased(elapsed / duration))
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            self?.arrive(at: index)
        }
    }

    private func turn(to position: Double) {
        let now = ContinuousClock.now
        if EchoesTuning.shouldTick(
            from: self.position, to: position, elapsed: lastTick?.duration(to: now) ?? .seconds(1))
        {
            Haptics.tick()
            lastTick = now
        }
        self.position = position
    }

    private func arrive(at index: Int, haptic: Bool = true) {
        run?.cancel()
        run = nil
        finger = nil
        swipeTarget = nil
        position = dial.stations[index].position
        cycle &+= 1
        applyPendingLineup()
        if haptic { Haptics.firmTap() }
    }
}
