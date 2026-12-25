import AVFoundation
import Foundation
import Testing
@testable import immich_native

struct EchoesTuningTests {
    private let today = LocalClock.date(year: 2026, month: 12, day: 23)

    @Test func excludesBadVoicesAndRemovedRecordingsFromTheDialAndCount() {
        let good = clip("good", date: today)
        let bad = clip("bad", date: today, bad: true)
        let voice = clip("voice", date: today, sound: .voices)
        let live = clip("motion", assetID: "live", date: today)
        let ordinary = clip("removed", date: today)
        let clips = [bad, voice, good, live, ordinary]
        #expect(EchoesTuning.playable(clips, removed: ["live", "removed"]) == [good])
        let dial = EchoesTuning.Dial(clips: clips, day: today)
        #expect(Set(dial.stations.map(\.id)) == ["good", "motion", "removed"])
    }

    @Test func keepsTheTwoHighestScoresAndRotatesTheThirdDailyInEachCrowdedYear() {
        let scores = [0.6, 0.9, 1.0, 0.7, 0.8]
        let crowded = scores.enumerated().map { index, score in
            clip("a\(index)", date: LocalClock.date(year: 2024, month: index + 1), score: score)
        }
        let uncrowded = (1...3).map { day in clip("b\(day)", date: LocalClock.date(year: 2025, day: day)) }
        let library = crowded + uncrowded
        var choices: Set<String> = []
        for offset in 0..<3 {
            let day = today.addingTimeInterval(Double(offset) * 86_400)
            let dial = EchoesTuning.Dial(clips: library, day: day)
            let firstYear = dial.stations.filter { $0.clip.recording.year == 2024 }
            #expect(firstYear.count == 3)
            #expect(Set(firstYear.map(\.id)).isSuperset(of: ["a1", "a2"]))
            #expect(dial.stations.suffix(3).map(\.id) == ["b1", "b2", "b3"])
            #expect(EchoesTuning.Dial(clips: library.reversed(), day: day) == dial)
            choices.formUnion(firstYear.map(\.id).filter { $0 != "a1" && $0 != "a2" })
        }
        #expect(choices == ["a0", "a3", "a4"])
    }

    @Test func positionsUseFullWallClockDatesIncludingLeapYears() {
        let leapDay = LocalClock.date(year: 2024, month: 2, day: 29).addingTimeInterval(43_200)
        #expect(close(EchoesTuning.position(of: leapDay), 2024 + 59.5 / 366))
        #expect(EchoesTuning.position(of: LocalClock.date(year: 2025)) == 2025)
        #expect(EchoesTuning.position(of: LocalClock.date(year: 2024, month: 7, day: 2)) == 2024.5)
    }

    @Test func leavesIsolatedSoundsInPlaceAndSpreadsClustersAcrossYearBoundaries() {
        let positions = [2021.2, 2023.92, 2023.98, 2024.03, 2026.1]
        let corrected = EchoesTuning.separate(positions)
        #expect(close(corrected[0], positions[0]))
        #expect(close(corrected[4], positions[4]))
        #expect(close(corrected[2] - corrected[1], 0.3))
        #expect(close(corrected[3] - corrected[2], 0.3))
        #expect(close(corrected[1...3].reduce(0, +), positions[1...3].reduce(0, +)))
        #expect(EchoesTuning.separate([]).isEmpty)
        #expect(EchoesTuning.separate([2023.5]) == [2023.5])
    }

    @Test func strengthKeepsTheFlatCenterAndFadesToZeroBeforeAnotherStation() {
        #expect(EchoesTuning.strength(distance: 0) == 1)
        #expect(EchoesTuning.strength(distance: 0.03) == 1)
        #expect(close(EchoesTuning.strength(distance: 0.21), 0.5))
        #expect(close(EchoesTuning.strength(distance: 0.39), 0))
        #expect(close(EchoesTuning.strength(distance: 0.165, neighborGap: 0.6), 0.5))
        #expect(close(EchoesTuning.strength(distance: 0.3, neighborGap: 0.6), 0))

        let dial = EchoesTuning.Dial(
            clips: [
                clip("a", date: LocalClock.date(year: 2024)),
                clip("b", date: LocalClock.date(year: 2024, month: 7, day: 2)),
            ], day: today)
        #expect(close(dial.strength(at: 2024.25, for: 0), 0))
        #expect(close(dial.strength(at: 2024.25, for: 1), 0))
        #expect(dial.strength(at: 2023.75, for: 0) > 0)
    }

    @Test func stationsAreChronologicalAndWrap() {
        let dial = EchoesTuning.Dial(
            clips: [
                clip("c", date: LocalClock.date(year: 2025)), clip("a", date: LocalClock.date(year: 2023)),
                clip("b", date: LocalClock.date(year: 2024)),
            ], day: today)
        #expect(dial.stations.map(\.id) == ["a", "b", "c"])
        #expect(dial.nearest(to: 2023.5) == 0)
        #expect(dial.next(from: 2) == 0)
        #expect(dial.next(from: 0, direction: -1) == 2)
    }

    @Test func aSwipeStopsAtTheNextStationAndASecondOneGoesFurther() {
        let dial = EchoesTuning.Dial(
            clips: (2020...2025).map { clip("\($0)", date: LocalClock.date(year: $0)) }, day: today)
        for direction in [1.0, -1.0] {
            // However far and hard the swipe.
            var swipe = EchoesTuning.Drag(at: 2022)
            swipe.move(to: 0.4 * direction, quick: true, on: dial)
            #expect(close(swipe.position, 2022 + 0.4 * direction))
            #expect(swipe.landing(carry: 5 * direction, quick: true, on: dial) == 2 + Int(direction))
            #expect(swipe.landing(carry: 0, quick: true, on: dial) == 2 + Int(direction))
            swipe.move(to: 2.7 * direction, quick: true, on: dial)
            #expect(swipe.resting)
            #expect(close(swipe.position, 2022 + direction))
            #expect(swipe.landing(carry: 5 * direction, quick: true, on: dial) == 2 + Int(direction))

            // Again while the dial still runs to the first one.
            var again = EchoesTuning.Drag(at: 2022 + 0.5 * direction, passing: 2022 + direction)
            again.move(to: 0.1 * direction, quick: true, on: dial)
            #expect(again.landing(carry: 2 * direction, quick: true, on: dial) == 2 + 2 * Int(direction))
            again.move(to: 3 * direction, quick: true, on: dial)
            #expect(close(again.position, 2022 + 2 * direction))
        }
        var end = EchoesTuning.Drag(at: 2025)
        end.move(to: 1, quick: true, on: dial)
        #expect(end.position == 2025)
        #expect(end.landing(carry: 3, quick: true, on: dial) == 5)
    }

    @Test func aLongDragCatchesOnEachStationUntilPulledPast() {
        let dial = EchoesTuning.Dial(
            clips: (2020...2025).map { clip("\($0)", date: LocalClock.date(year: $0)) }, day: today)
        let hold = EchoesTuning.Drag.hold
        var drag = EchoesTuning.Drag(at: 2022)
        drag.move(to: 1 + hold * 0.9, quick: false, on: dial)
        #expect(drag.resting)
        #expect(drag.position == 2023)
        drag.move(to: 1 + hold + 0.3, quick: false, on: dial)
        #expect(!drag.resting)
        #expect(close(drag.position, 2023.3))
        #expect(drag.landing(carry: 0, quick: false, on: dial) == 3)
        #expect(drag.landing(carry: 0.5, quick: false, on: dial) == 4)
        // Turning around leaves a caught station without the pull it had built up.
        drag.move(to: 2 + hold * 1.5, quick: false, on: dial)
        #expect(drag.position == 2024)
        drag.move(to: 2 + hold * 1.5 - hold - 0.2, quick: false, on: dial)
        #expect(close(drag.position, 2023.8))
    }

    @Test func handlesEmptyAndSingleStationDials() {
        let empty = EchoesTuning.Dial(clips: [], day: today)
        #expect(empty.next(from: 0) == nil)
        #expect(EchoesTuning.Drag(at: 2024).landing(carry: 10, quick: true, on: empty) == nil)
        let only = EchoesTuning.Dial(clips: [clip("a", date: today)], day: today)
        #expect(only.nearest(to: 2000) == 0)
        #expect(only.next(from: 0) == 0)
        #expect(EchoesTuning.Drag(at: 2024).landing(carry: -15, quick: true, on: only) == 0)
    }

    @Test func runTimingAndHapticsFollowTheDialAndShortSoundsPlayTwice() {
        #expect(close(EchoesTuning.runSeconds(distance: 1), 0.96))
        #expect(close(EchoesTuning.runSeconds(distance: -2), 1.07))
        #expect(EchoesTuning.runSeconds(distance: 20) == 1.7)
        #expect(EchoesTuning.eased(0) == 0)
        #expect(EchoesTuning.eased(0.5) == 0.5)
        #expect(EchoesTuning.eased(1) == 1)
        #expect(EchoesTuning.shouldTick(from: 2024.9, to: 2025, elapsed: .milliseconds(55)))
        #expect(!EchoesTuning.shouldTick(from: 2025, to: 2024.9, elapsed: .milliseconds(54)))
        #expect(!EchoesTuning.shouldTick(from: 2024.1, to: 2024.9, elapsed: .seconds(1)))
        #expect(EchoesTuning.repeats(duration: 3.99) == 2)
        #expect(EchoesTuning.repeats(duration: 4) == 1)
    }

    @MainActor @Test func removalRetunesToAnotherStationAndThenToAnEmptyDial() {
        let older = clip("a", date: LocalClock.date(year: 2023))
        let newer = clip("b", date: LocalClock.date(year: 2024))
        let radio = EchoesRadio()
        radio.update(clips: [older, newer], day: today)
        #expect(radio.station?.id == "b")
        #expect(!radio.isListening && !radio.isPreparing)
        radio.update(clips: [older], day: today)
        #expect(radio.station?.id == "a")
        #expect(radio.strength == 1)
        #expect(!radio.isListening)
        radio.update(clips: [], day: today)
        #expect(radio.station == nil)
        #expect(!radio.isTuning)
    }

    @MainActor @Test func tileTunesOncePerOpeningAndKeepsTheRadioLanding() throws {
        let clips = [
            clip("a", date: LocalClock.date(year: 2023)), clip("b", date: LocalClock.date(year: 2024)),
            clip("c", date: LocalClock.date(year: 2025)),
        ]
        let dial = EchoesTuning.Dial(clips: clips, day: today)
        var tile = EchoesTuning.TileSelection(id: nil)
        #expect(tile.station(in: dial)?.id == "c")
        let firstTuning = tile.tune(in: dial)
        let first = try #require(firstTuning)
        #expect(first.from.id == "c")
        #expect(first.to.id == "a")
        #expect(tile.station(in: dial)?.id == "a")
        #expect(tile.tune(in: dial) == nil)

        let radio = EchoesRadio()
        radio.update(clips: clips, day: today, startingAt: tile.station(in: dial)?.id)
        #expect(radio.station?.id == "a")
        #expect(!radio.isListening)
        radio.setReduceMotion(true)
        radio.step()
        tile.remember(try #require(radio.station?.id))
        #expect(tile.station(in: dial)?.id == "b")
        #expect(tile.tune(in: dial) == nil)
        tile.reopen()
        #expect(tile.tune(in: dial)?.to.id == "c")

        let replacement = EchoesTuning.Dial(clips: Array(clips.prefix(2)), day: today)
        #expect(tile.station(in: replacement)?.id == "b")
    }

    @MainActor @Test func lineupChangesKeepPlaybackUntilTheCurrentSoundGoesAway() async throws {
        let audio = RadioPlaybackProbe()
        let radio = EchoesRadio(audio: audio)
        defer { radio.stop() }
        let old = clip("old", date: LocalClock.date(year: 2024, month: 1), score: 0.5)
        let added = (2...5).map { clip("new-\($0)", date: LocalClock.date(year: 2024, month: $0), score: 0.9) }
        radio.update(clips: [old], day: today)
        radio.listen { URL(fileURLWithPath: "/\($0.id).caf") }
        let deadline = ContinuousClock.now + .seconds(10)
        while !radio.isListening, .now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        try #require(radio.isListening)

        radio.update(clips: added + [old], day: today)
        #expect(radio.isListening)
        #expect(radio.station?.id == old.id)
        #expect(radio.strength == 1)
        #expect(radio.dial.stations.count == 3)
        let sources = Set(radio.dial.stations.map(\.id))
        let updateDeadline = ContinuousClock.now + .seconds(10)
        while await audio.prepared != sources, .now < updateDeadline { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await audio.prepared == sources)
        #expect(await audio.stops == 0)

        radio.update(clips: added, day: today)
        #expect(!radio.isListening)
        #expect(radio.station?.id != old.id)
    }

    @MainActor @Test func aRecordingCarriesOnFromWhereTheRadioWas() async throws {
        let radio = EchoesRadio(audio: RadioPlaybackProbe())
        radio.update(
            clips: [clip("a", date: LocalClock.date(year: 2023)), clip("b", date: LocalClock.date(year: 2024))],
            day: today)
        let station = try #require(radio.station)
        let start = station.clip.moment.start
        #expect(radio.recordingTime(of: station) == start)
        radio.listen { URL(fileURLWithPath: "/\($0.id).caf") }
        let deadline = ContinuousClock.now + .seconds(10)
        while radio.recordingTime(of: station) == start, .now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        await radio.stopAndWait()
        #expect(radio.recordingTime(of: station) == start + min(1.5, station.clip.moment.duration))
        #expect(radio.recordingTime(of: radio.dial.stations[0]) == radio.dial.stations[0].clip.moment.start)
    }

    @MainActor @Test func aVideoStartsWithSoundInTheMiddle() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".caf")
        defer { try? FileManager.default.removeItem(at: file) }
        try writeSilence(seconds: 10, to: file)
        let video = VideoController()
        video.load(AVPlayerItem(url: file))
        video.playWithSound(from: 4)
        defer { video.stop() }
        let deadline = ContinuousClock.now + .seconds(5)
        while video.player.currentTime().seconds <= 4, .now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        #expect(video.player.currentTime().seconds > 4)
        #expect(video.player.currentTime().seconds < 9.5)
        #expect(!video.player.isMuted)
    }

    private func writeSilence(seconds: Double, to url: URL) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 22_050, channels: 1))
        let buffer = try #require(
            AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(22_050 * seconds)))
        buffer.frameLength = buffer.frameCapacity
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
    }

    private func close(_ lhs: Double, _ rhs: Double) -> Bool { abs(lhs - rhs) < 0.000_001 }

    private func clip(
        _ id: String, assetID: String? = nil, date: Date, score: Double = 0.8,
        sound: EchoesRules.Sound = .laughter, bad: Bool = false
    ) -> EchoesRules.Clip {
        let recording = EchoesRules.Recording(assetID: assetID ?? id, videoID: id, localDate: date, thumbhash: nil)
        let moment = EchoesRules.Moment(sound: sound, start: 0, duration: 4, confidence: 0.8, score: score)
        return EchoesRules.Clip(recording: recording, moment: moment, fileID: UUID(), isBad: bad)
    }
}

private actor RadioPlaybackProbe: EchoesRadioPlayback {
    private(set) var prepared: Set<String> = []
    private(set) var stops = 0

    func start(_ files: [EchoesRadioAudio.Source], owner: UUID) throws {}
    func prepare(_ files: [EchoesRadioAudio.Source], owner: UUID) {
        prepared = Set(files.map(\.id))
    }
    func update(owner: UUID, id: String?, strength: Double, cycle: Int?) -> EchoesRadioAudio.Feedback {
        .level(0, elapsed: 1.5)
    }
    func stop(owner: UUID) { stops += 1 }
}
