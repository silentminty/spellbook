import AVFoundation
import Foundation
import Testing
@testable import immich_native

nonisolated private func video(
    _ id: String, year: Int = 2024, duration: Int? = 15_000, favorite: Bool = false, trashed: Bool = false
) -> Asset {
    Asset(
        id: id, fileCreatedAt: LocalClock.date(year: year), localOffsetHours: 0, isImage: false, ratio: 1,
        durationMs: duration, isFavorite: favorite, isTrashed: trashed)
}

nonisolated private func livePhoto(_ id: String, year: Int = 2024, trashed: Bool = false) -> Asset {
    Asset(
        id: id, fileCreatedAt: LocalClock.date(year: year), localOffsetHours: 0, isImage: true, ratio: 1,
        livePhotoVideoId: id + "-motion", isFavorite: false, isTrashed: trashed)
}

nonisolated private func moment(_ sound: EchoesRules.Sound = .laughter, score: Double = 0.8) -> EchoesRules.Moment {
    EchoesRules.Moment(sound: sound, start: 0, duration: 1.5, confidence: 0.8, score: score)
}

nonisolated private func clip(
    _ id: String, year: Int = 2024, sound: EchoesRules.Sound = .laughter, score: Double = 0.8, bad: Bool = false
) -> EchoesRules.Clip {
    let recording = EchoesRules.Recording(
        assetID: id, videoID: id, localDate: LocalClock.date(year: year), thumbhash: nil)
    return EchoesRules.Clip(recording: recording, moment: moment(sound, score: score), fileID: UUID(), isBad: bad)
}

struct EchoesRulesTests {
    @Test func selectsEligibleUnheardRecordingsAndUsesWallClockYears() {
        let shifted = Asset(
            id: "shifted", fileCreatedAt: LocalClock.date(year: 2025), localOffsetHours: -1,
            isImage: false, ratio: 1, durationMs: 60_000, isFavorite: false, isTrashed: false)
        var still = livePhoto("still")
        still.livePhotoVideoId = nil
        var rng = SeededGenerator(seed: 1)
        let selected = EchoesRules.select(
            from: [
                shifted, still, livePhoto("live"), video("live-motion"), video("long", duration: 60_001),
                video("unknown", duration: nil), video("trash", trashed: true), video("removed"), video("heard"),
                livePhoto("trashed-live", trashed: true), video("trashed-live-motion"),
                livePhoto("trash-motion"), video("trash-motion-motion", trashed: true),
            ],
            removed: ["removed"], favorites: [:], listened: ["heard"], clips: [], using: &rng
        )
        #expect(Set(selected.map(\.assetID)) == ["shifted", "live"])
        #expect(selected.allSatisfy { $0.year == 2024 })
        #expect(selected.first(where: \.isLivePhoto)?.videoID == "live-motion")
    }

    @Test func takesYearsInTurnStartingWithTheFewestSoundsAndFavoritesFirst() {
        let items = [2020, 2023].flatMap { year in
            [
                video("ordinary-\(year)", year: year, favorite: true), video("override-\(year)", year: year),
                video("second-\(year)", year: year), video("third-\(year)", year: year),
                livePhoto("live-\(year)", year: year),
            ]
        }
        let overrides = ["ordinary-2020": false, "ordinary-2023": false, "override-2020": true, "override-2023": true]
        var rng = SeededGenerator(seed: 2)
        var replay = SeededGenerator(seed: 2)
        let kept = [clip("retained", year: 2020)]
        let selected = EchoesRules.select(
            from: items, removed: [], favorites: overrides, listened: [], clips: kept, using: &rng)
        #expect(
            selected
                == EchoesRules.select(
                    from: items, removed: [], favorites: overrides, listened: [], clips: kept, using: &replay))
        #expect(selected.prefix(2).map(\.assetID) == ["override-2023", "override-2020"])
        #expect(selected.map(\.year) == [2023, 2020, 2023, 2020, 2023, 2020, 2023, 2020, 2023, 2020])
        #expect(selected.enumerated().filter { $0.element.isLivePhoto }.map(\.offset) == [6, 7])
    }

    @Test func recognizesEveryLabelAtTheThresholdAndIgnoresUnknownLabels() {
        for (sound, weight, labels) in EchoesRules.labels {
            for label in labels {
                guard case .moment(let match) = EchoesRules.match(in: [window(0, [label: 0.5])]) else {
                    Issue.record("Expected a match for \(label)")
                    continue
                }
                #expect(match.sound == sound)
                #expect(match.confidence == 0.5)
                #expect(match.score == 0.5 * weight)
                #expect(EchoesRules.match(in: [window(0, [label: 0.49])]) == .noMatch)
            }
        }
        #expect(EchoesRules.match(in: [window(0, ["unknown": 1])]) == .noMatch)
    }

    @Test func choosesTheWeightedSoundAndAveragesItsAliasesAcrossTheRun() {
        let windows = [
            window(0, ["speech": 0.99]),
            window(0.75, ["laughing_unknown": 1, "laughter": 0.6, "speech": 0.9]),
            window(1.5, ["giggling": 0.9, "chuckle_chortle": 0.7, "speech": 0.9]),
            window(2.25, ["snicker": 0.75, "speech": 0.9]),
            window(3, ["speech": 0.99]),
        ]
        #expect(
            EchoesRules.match(in: windows)
                == .moment(
                    .init(
                        sound: .laughter, start: 0.75,
                        duration: 3, confidence: 0.75, score: 0.75)))
    }

    @Test func limitsTheBestRunToEightSecondsAroundTheStrongestWindow() {
        let windows = (0..<22).map { i in window(Double(i) * 0.75, ["music": i == 14 ? 1 : 0.6]) }
        guard case .moment(let match) = EchoesRules.match(in: windows) else {
            Issue.record("Expected a music clip")
            return
        }
        #expect(match.start <= 10.5)
        #expect(match.start + match.duration >= 12)
        #expect(match.duration == 7.5)
    }

    @Test func rejectsWindAtEqualConfidenceAndDoesNotBridgeARejectedWindow() {
        #expect(EchoesRules.match(in: [window(0, [EchoesRules.windLabel: 0.9])]) == .wind)
        #expect(EchoesRules.match(in: [window(0, ["rain": 0.8, EchoesRules.windLabel: 0.8])]) == .wind)
        let windows = [
            window(0, ["rain": 0.9, EchoesRules.windLabel: 0.89]),
            window(0.75, ["rain": 0.99, EchoesRules.windLabel: 0.99]),
            window(1.5, ["rain": 0.6]),
        ]
        guard case .moment(let match) = EchoesRules.match(in: windows) else {
            Issue.record("Expected one usable window")
            return
        }
        #expect(match.start == 0)
        #expect(match.duration == 1.5)
    }

    @Test func evictsOnlyTheWeakestInTheBestRepresentedYearAndRequiresImprovement() {
        let weakest = clip("weakest-in-crowded-year", score: 0.55)
        let kept =
            [weakest] + (0..<99).map { clip("crowded-\($0)", score: 0.8) }
            + (0..<50).map { clip("sparse-\($0)", year: 2020, score: 0.2) }
        #expect(EchoesRules.retention(for: moment(score: 0.7), in: Array(kept.dropLast())) == .keep)
        #expect(EchoesRules.retention(for: moment(score: 0.7), in: kept) == .replace(0))
        #expect(EchoesRules.retention(for: moment(score: 0.55), in: kept) == .discard)
    }

    @Test func onlyReportsNamesAndCountsAndIdentifiesVoices() {
        let heard = [clip("sample-one"), clip("sample-two", bad: true), clip("sample-three", sound: .voices)]
        #expect(heard.filter(\.isVoice).count == 1)
        #expect(EchoesRules.summary(of: heard) == "laughter, 2 found, 1 bad\nvoices, 1 found, 0 bad")
    }

    @Test func onlyUsesMeteredConnectionsAfterOptInAndNeverConstrainedOnes() {
        func access(online: Bool = true, expensive: Bool, constrained: Bool = false, allow: Bool) -> EchoesRules.Access
        {
            .resolve(online: online, expensive: expensive, constrained: constrained, allowCellular: allow)
        }
        #expect(access(expensive: false, allow: false) == .wifiOnly)
        #expect(access(expensive: true, allow: false) == .waitingForWiFi)
        #expect(access(expensive: true, allow: true) == .cellularAllowed)
        for expensive in [false, true] {
            for allow in [false, true] {
                #expect(access(expensive: expensive, constrained: true, allow: allow) == .lowDataMode)
                #expect(!access(online: false, expensive: expensive, allow: allow).canDownload)
            }
        }
    }

    private func window(_ start: TimeInterval, _ labels: [String: Double]) -> EchoesRules.Window {
        .init(start: start, duration: 1.5, labels: labels)
    }
}

@MainActor struct EchoesStoreTests {
    private let server = URL(string: "https://echoes.example")!
    private let otherServer = URL(string: "https://second-echoes.example")!
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private var wifi: () -> EchoesRules.Access { { .wifiOnly } }

    @Test func stopsAndCarriesOnAcrossLaunchesIncludingTheInFlightRecording() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let gate = RoundGate()
        let assets = [video("first", year: 2020), video("second", year: 2021), video("third", year: 2022)]
        let original = makeStore { id, _ in
            if id == "second" { await gate.pause() }
            return .withoutSound
        }
        original.updateLibrary(assets)
        let task = try #require(original.start())
        await gate.waitUntilPaused()
        original.stop()
        await gate.release()
        await task.value
        #expect(original.listenedCount == 1)
        #expect(original.progress?.completed == 1)

        let log = Downloads()
        let reopened = makeStore { id, _ in
            await log.record(id)
            return .withoutSound
        }
        await reopened.updateLibrary(assets)?.value
        await reopened.start()?.value
        #expect(await log.ids == ["second", "third"])
        #expect(reopened.listenedCount == 3)
        #expect(reopened.progress?.completed == 3)
        #expect(reopened.withoutSoundCount == 3)
    }

    @Test func retriesOnlyFailedDownloadsInANewRound() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = Downloads()
        let store = makeStore { id, _ in
            let first = await log.record(id)
            if id == "retry", first { return .downloadFailed }
            if id == "wind" { return .wind }
            if id == "broken" { return .unreadable }
            return .noMatch
        }
        store.updateLibrary([video("retry"), video("wind"), video("broken")])
        await store.start()?.value
        #expect(store.listenedCount == 2)
        #expect(store.windCount == 1)
        #expect(store.unmatchedCount == 1)
        await store.start()?.value
        #expect(store.listenedCount == 3)
        #expect(await log.ids.filter { $0 == "retry" }.count == 2)
        #expect(await log.ids.count == 4)
    }

    @Test func neverDownloadsUntilStartedAndRespectsNetworkAccess() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        var access = EchoesRules.Access.waitingForWiFi
        let log = Downloads()
        let store = EchoesStore(server: server, root: folder, access: { access }) { id, policy in
            #expect(policy == .cellularAllowed)
            await log.record(id)
            return .withoutSound
        }
        store.updateLibrary([video("available")])
        #expect(await log.ids.isEmpty)
        #expect(store.start() == nil)
        access = .lowDataMode
        #expect(store.start() == nil)
        #expect(await log.ids.isEmpty)
        access = .cellularAllowed
        await store.start()?.value
        #expect(await log.ids == ["available"])
    }

    @Test func removesTrashedAndDeletedClipsWithoutRemovingThemForAPartialSnapshot() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var trashed = livePhoto("trash")
        let deleted = video("deleted")
        let store = makeStore { _, _ in try foundClip() }
        store.updateLibrary([trashed, deleted])
        await store.start()?.value
        let soundFiles = store.clips.map { store.clipURL($0) }
        #expect(soundFiles.count == 2)
        await store.updateLibrary([], complete: false)?.value
        #expect(store.clips.count == 2)
        await store.updateLibrary([trashed], removed: [deleted.id], pendingRemovals: [deleted.id])?.value
        #expect(store.clips.count == 2)
        trashed.isTrashed = true
        await store.updateLibrary([trashed])?.value
        #expect(store.clips.isEmpty)
        #expect(store.listenedCount == 2)
        #expect(soundFiles.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
    }

    @Test func persistsSeparatelyPerServerExcludesBackupsAndClearsOnSignOutOrReset() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = makeStore { _, _ in try foundClip() }
        let other = EchoesStore(server: otherServer, root: folder, access: wifi) { _, _ in try foundClip(.voices) }
        first.updateLibrary([video("a")])
        other.updateLibrary([video("a")])
        await first.start()?.value
        await other.start()?.value
        let original = try #require(first.clips.first)
        await first.markBad(original).value
        let file = first.clipURL(original)
        #expect(
            try file.deletingLastPathComponent().resourceValues(forKeys: [.isExcludedFromBackupKey])
                .isExcludedFromBackup == true)
        let reopened = makeStore { _, _ in .withoutSound }
        #expect(reopened.listenedCount == 1)
        #expect(reopened.clips.first?.isBad == true)
        #expect(other.clips.first?.isVoice == true)
        await reopened.signOut().value
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(reopened.listenedCount == 0)
        #expect(other.listenedCount == 1)
        await other.startOver().value
        #expect(other.clips.isEmpty)
        #expect(other.listenedCount == 0)
    }

    @Test func selectsAtMostFortyFromOneHundredThousandAssetsAndAwaitsOneAtATime() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let assets = await Self.largeLibrary()
        let log = Downloads()
        let store = makeStore { id, _ in
            await log.record(id)
            return .withoutSound
        }
        store.updateLibrary(assets)
        let round = store.start()
        #expect(store.start() == nil)
        await round?.value
        #expect(store.progress?.total == 40)
        #expect(store.listenedCount == 40)
        #expect(await Set(log.ids).count == 40)
    }

    @Test func automaticRoundWaitsForSettledHomeAndACompleteLibraryAndRunsOncePerOpening() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = Downloads()
        let store = makeStore { id, _ in
            await log.record(id)
            return .withoutSound
        }
        let assets = (0..<60).map { video("recording-\($0)") }
        await store.updateLibrary(assets, complete: false)?.value
        store.setActive(true)
        #expect(store.homeDidSettle() == nil)
        #expect(!store.isRunning)

        store.enteredBackground()
        await store.updateLibrary(assets)?.value
        store.setActive(true)
        #expect(!store.isRunning)
        let first = try #require(store.homeDidSettle())
        await first.value
        #expect(await log.ids.count == 40)
        #expect(store.homeDidSettle() == nil)

        store.enteredBackground()
        store.setActive(true)
        #expect(!store.isRunning)
        let next = try #require(store.homeDidSettle())
        await next.value
        #expect(await log.ids.count == 48)

        let reopened = makeStore { id, _ in
            await log.record(id)
            return .withoutSound
        }
        await reopened.updateLibrary(assets)?.value
        reopened.setActive(true)
        await reopened.homeDidSettle()?.value
        #expect(await Set(log.ids).count == 56)
    }

    @Test func interruptedFirstRoundResumesWithEightRecordingsInTheNextOpening() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let gate = RoundGate()
        let log = Downloads()
        let store = makeStore { id, _ in
            if await log.ids.isEmpty {
                await log.record(id)
                await gate.pause()
            } else {
                await log.record(id)
            }
            return .withoutSound
        }
        store.updateLibrary((0..<50).map { video("recording-\($0)") })
        store.setActive(true)
        let first = try #require(store.homeDidSettle())
        await gate.waitUntilPaused()
        store.enteredBackground()
        await gate.release()
        await first.value
        #expect(store.listenedCount == 0)
        store.setActive(true)
        let next = try #require(store.homeDidSettle())
        await next.value
        #expect(store.listenedCount == 8)
        #expect(store.progress?.total == 40)
    }

    @Test func automaticRoundResumesOnAllowedNetworkWithoutBeingStoppedByTheDeveloperList() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var access = EchoesRules.Access.waitingForWiFi
        let gate = RoundGate()
        let log = Downloads()
        let store = EchoesStore(server: server, root: folder, access: { access }) { id, _ in
            let first = await log.record(id)
            if id == "second", first { await gate.pause() }
            return .withoutSound
        }
        store.updateLibrary([video("first", year: 2020), video("second", year: 2021), video("third", year: 2022)])
        store.setActive(true)
        #expect(store.homeDidSettle() == nil)
        access = .wifiOnly
        let round = try #require(store.accessChanged())
        await gate.waitUntilPaused()
        store.stopManual()
        #expect(!round.isCancelled)
        #expect(store.start() == nil)
        access = .lowDataMode
        #expect(store.accessChanged() == nil)
        #expect(round.isCancelled)
        await gate.release()
        await round.value
        #expect(store.listenedCount == 1)
        access = .cellularAllowed
        let resumed = try #require(store.accessChanged())
        await resumed.value
        #expect(await log.ids == ["first", "second", "second", "third"])
        #expect(store.listenedCount == 3)
        #expect(store.accessChanged() == nil)
    }

    @Test func queuedEditsKeepOneOrderedSnapshotAndResetClearsAnInFlightRound() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let gate = RoundGate()
        let store = makeStore { id, _ in
            if id == "later" { await gate.pause() }
            return try foundClip()
        }
        let assets = [video("a", year: 2020), video("b", year: 2021)]
        store.updateLibrary(assets)
        await store.start()?.value
        let a = try #require(store.clips.first { $0.id == "a" })
        let b = try #require(store.clips.first { $0.id == "b" })
        let first = store.markBad(a)
        let second = store.markBad(b)
        let third = store.markBad(a)
        #expect(await first.value)
        #expect(await second.value)
        #expect(await third.value)
        let reopened = makeStore { _, _ in .withoutSound }
        #expect(reopened.clips.first { $0.id == "a" }?.isBad == false)
        #expect(reopened.clips.first { $0.id == "b" }?.isBad == true)
        #expect(reopened.listenedCount == 2)

        await store.updateLibrary(assets + [video("later", year: 2022)])?.value
        let round = try #require(store.start())
        await gate.waitUntilPaused()
        let mark = store.markBad(a)
        let reset = store.startOver()
        await gate.release()
        _ = await mark.value
        #expect(await reset.value)
        await round.value
        #expect(store.clips.isEmpty && store.listenedCount == 0)
        #expect(!FileManager.default.fileExists(atPath: store.clipURL(a).deletingLastPathComponent().path))
    }

    @concurrent nonisolated private static func largeLibrary() async -> [Asset] {
        (0..<100_000).map { video("recording-\($0)", year: 2000 + $0 % 20) }
    }

    private func makeStore(listen: @escaping EchoesListener.Listen) -> EchoesStore {
        EchoesStore(server: server, root: folder, seed: 3, access: wifi, listen: listen)
    }
}

nonisolated private func foundClip(_ sound: EchoesRules.Sound = .laughter) throws -> EchoesListener.Outcome {
    let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".caf")
    try Data([0]).write(to: file)
    return .clip(moment(sound), file)
}

private actor Downloads {
    private(set) var ids: [String] = []

    @discardableResult func record(_ id: String) -> Bool {
        let first = !ids.contains(id)
        ids.append(id)
        return first
    }
}

private actor RoundGate {
    private var paused: CheckedContinuation<Void, Never>?
    private var waiting: CheckedContinuation<Void, Never>?

    func pause() async {
        await withCheckedContinuation {
            paused = $0
            waiting?.resume()
            waiting = nil
        }
    }

    func waitUntilPaused() async {
        if paused == nil { await withCheckedContinuation { waiting = $0 } }
    }

    func release() {
        paused?.resume()
        paused = nil
    }
}

struct EchoesListenerTests {
    @Test func streamsTheAudioAndSavesOnlyTheSelectedNormalizedMonoClip() async throws {
        let input = try Self.makeAudio(amplitude: 0.04)
        let outcome = try await EchoesListener.listen(videoID: "test", download: { _ in input }) { source in
            var frames = 0
            while let (buffer, _) = try await source.next() { frames += Int(buffer.frameLength) }
            #expect(frames == 66_150)
            return [.init(start: 0.75, duration: 1.5, labels: ["laughter": 0.8])]
        }
        #expect(!FileManager.default.fileExists(atPath: input.path))
        guard case .clip(let match, let output) = outcome else {
            Issue.record("Expected a saved clip")
            return
        }
        defer { try? FileManager.default.removeItem(at: output) }
        #expect(match.sound == .laughter)
        #expect(match.start == 0.75)
        let file = try AVAudioFile(forReading: output)
        #expect(file.fileFormat.channelCount == 1)
        #expect(file.fileFormat.commonFormat == .pcmFormatInt16)
        #expect(abs(Double(file.length) / file.fileFormat.sampleRate - 1.5) < 0.02)
    }

    @Test func rejectsSilenceEvenWithAClassificationAndCleansUpUnreadableDownloads() async throws {
        let silence = try Self.makeAudio(amplitude: 0)
        let noSound = try await EchoesListener.listen(videoID: "silent", download: { _ in silence }) { source in
            while try await source.next() != nil {}
            return [.init(start: 0, duration: 1.5, labels: ["laughter": 1])]
        }
        guard case .withoutSound = noSound else {
            Issue.record("Expected silent audio to be rejected")
            return
        }
        #expect(!FileManager.default.fileExists(atPath: silence.path))

        let unreadable = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".mp4")
        try Data([0]).write(to: unreadable)
        let failed = try await EchoesListener.listen(videoID: "broken", download: { _ in unreadable })
        guard case .unreadable = failed else {
            Issue.record("Expected the recording to be unreadable")
            return
        }
        #expect(!FileManager.default.fileExists(atPath: unreadable.path))
    }

    @Test func cancellationRemovesTheDownloadedRecording() async throws {
        let input = try Self.makeAudio(amplitude: 0.1)
        let gate = RoundGate()
        let task = Task {
            try await EchoesListener.listen(videoID: "test", download: { _ in input }) { _ in
                await gate.pause()
                return []
            }
        }
        await gate.waitUntilPaused()
        task.cancel()
        await gate.release()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!FileManager.default.fileExists(atPath: input.path))
    }

    @Test func removesOnlyItsOwnLeftovers() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in [EchoesListener.temporaryName("mp4"), EchoesListener.temporaryName("caf"), "other.mp4"] {
            try Data([0]).write(to: folder.appending(path: name))
        }
        EchoesListener.removeLeftovers(in: folder)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["other.mp4"])
    }

    @Test func appliesFadesMatchesLoudnessAndCapsPeaks() {
        var quiet = Array(repeating: Float(0.03), count: 1_000)
        var loud = Array(repeating: Float(0.6), count: 1_000)
        #expect(quiet.withUnsafeMutableBufferPointer { EchoesListener.normalize($0, sampleRate: 1_000) })
        #expect(loud.withUnsafeMutableBufferPointer { EchoesListener.normalize($0, sampleRate: 1_000) })
        #expect(quiet.first == 0 && quiet.last == 0)
        #expect(abs(quiet[500] - loud[500]) < 0.0001)
        quiet[500] = 10
        #expect(quiet.withUnsafeMutableBufferPointer { EchoesListener.normalize($0, sampleRate: 1_000) })
        #expect(quiet[500] <= 0.95)
    }

    nonisolated private static func makeAudio(amplitude: Float) throws -> URL {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".caf")
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 22_050, channels: 1))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 66_150))
        buffer.frameLength = buffer.frameCapacity
        let samples = try #require(buffer.floatChannelData?[0])
        for i in 0..<Int(buffer.frameLength) { samples[i] = amplitude * sin(Float(i) * 0.1) }
        let audio = try AVAudioFile(forWriting: file, settings: format.settings)
        try audio.write(from: buffer)
        return file
    }
}
