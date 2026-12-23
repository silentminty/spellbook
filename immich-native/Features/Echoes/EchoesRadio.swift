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
    var isTuning: Bool { dragOrigin != nil || run != nil }

    private var index: Int? { dial.nearest(to: position) }
    private var dragOrigin: Double?
    private var run: Task<Void, Never>?
    @ObservationIgnored private let audio = EchoesRadioAudio()
    @ObservationIgnored private var playback: Task<Void, Never>?
    @ObservationIgnored private var owner: UUID?
    @ObservationIgnored private var cycle = 0
    @ObservationIgnored private var lastTick: ContinuousClock.Instant?
    @ObservationIgnored private var reduceMotion = false

    func update(_ dial: EchoesTuning.Dial) {
        guard self.dial != dial else { return }
        let previous = station
        if owner != nil || isTuning { stop() }
        self.dial = dial
        // Keep the station when still present, otherwise tune to the nearest surviving station.
        let next = dial.stations.first { $0.id == previous?.id }
            ?? previous.flatMap { station in dial.nearest(to: station.position).map { dial.stations[$0] } }
            ?? dial.stations.last
        if let next { position = next.position }
    }

    func setReduceMotion(_ reduceMotion: Bool) {
        guard reduceMotion != self.reduceMotion else { return }
        self.reduceMotion = reduceMotion
        if reduceMotion, isTuning, let index { arrive(at: index, haptic: false) }
    }

    func clearError() { playbackFailed = false }

    func listen(fileURL: (EchoesRules.Clip) -> URL) {
        guard owner == nil, station != nil else { return }
        let files = dial.stations.map { EchoesRadioAudio.Source(id: $0.id, url: fileURL($0.clip)) }
        let token = UUID()
        owner = token
        isPreparing = true
        playback = Task { [weak self, audio] in
            let ready: Set<String>
            do {
                ready = try await audio.start(files, owner: token)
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
            while !Task.isCancelled {
                guard let tuning = self?.audioPosition(), tuning.id.map(ready.contains) != false else {
                    self?.fail()
                    return
                }
                let feedback = await audio.update(owner: token, id: tuning.id, strength: tuning.strength, cycle: tuning.cycle)
                guard !Task.isCancelled, self?.owner == token else { return }
                switch feedback {
                case .level(let value):
                    if let self { level = 0.65 * level + 0.35 * value }
                case .finished:
                    if self?.audioPosition().cycle == tuning.cycle {
                        self?.step()
                    }
                case .interrupted:
                    self?.stop()
                    return
                case .unavailable:
                    self?.fail()
                    return
                }
                do { try await Task.sleep(for: .milliseconds(24)) }
                catch { return }
            }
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
        guard let owner else { return }
        self.owner = nil
        Task { [audio] in await audio.stop(owner: owner) }
    }

    private func settleMotion() {
        run?.cancel()
        run = nil
        dragOrigin = nil
        if let index { position = dial.stations[index].position }
    }

    func step(direction: Int = 1) {
        guard let index, let next = dial.next(from: index, direction: direction) else { return }
        move(to: next)
    }

    func drag(_ horizontal: Double) {
        guard dial.stations.count > 1 else { return }
        if dragOrigin == nil {
            run?.cancel()
            run = nil
            dragOrigin = position
        }
        guard let dragOrigin, !reduceMotion else { return }
        turn(to: dial.clamp(dragOrigin - horizontal / EchoesTuning.yearWidth))
    }

    func endDrag(_ horizontal: Double, predicted: Double) {
        guard let dragOrigin else { return }
        let proposed = dial.clamp(dragOrigin - horizontal / EchoesTuning.yearWidth)
        guard let index = EchoesTuning.settle(from: proposed,
                                              predictedExtra: (horizontal - predicted) / EchoesTuning.yearWidth,
                                              on: dial) else { return }
        move(to: index, dragged: true)
    }

    func cancelDrag() {
        if dragOrigin != nil, let index { move(to: index, dragged: true) }
    }

    private func move(to index: Int, dragged: Bool = false) {
        run?.cancel()
        run = nil
        dragOrigin = nil
        let start = position
        let end = dial.stations[index].position
        if reduceMotion || abs(end - start) < 0.0001 {
            withAnimation(reduceMotion ? .easeInOut(duration: 0.25) : nil) {
                arrive(at: index, haptic: end != start)
            }
            return
        }

        let duration = dragged ? min(0.6, 0.22 + 0.12 * abs(end - start)) : EchoesTuning.runSeconds(distance: end - start)
        run = Task { [weak self] in
            let began = ContinuousClock.now
            while !Task.isCancelled {
                let elapsed = began.duration(to: .now).seconds
                if elapsed >= duration { break }
                self?.turn(to: start + (end - start) * EchoesTuning.eased(elapsed / duration))
                do { try await Task.sleep(for: .milliseconds(16)) }
                catch { return }
            }
            guard !Task.isCancelled else { return }
            self?.arrive(at: index)
        }
    }

    private func turn(to position: Double) {
        let now = ContinuousClock.now
        if EchoesTuning.shouldTick(from: self.position, to: position, elapsed: lastTick?.duration(to: now) ?? .seconds(1)) {
            Haptics.tick()
            lastTick = now
        }
        self.position = position
    }

    private func arrive(at index: Int, haptic: Bool = true) {
        run?.cancel()
        run = nil
        dragOrigin = nil
        position = dial.stations[index].position
        cycle &+= 1
        if haptic { Haptics.firmTap() }
    }
}
