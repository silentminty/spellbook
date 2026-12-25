import CoreGraphics
import Foundation
import Testing
@testable import immich_native

struct FacePositionsTests {
    private actor Server {
        private(set) var asked: [String] = []
        private(set) var peak = 0
        private var active = 0
        var isStuck = false

        func setStuck(_ stuck: Bool) { isStuck = stuck }

        /// Everyone's face is in the middle, except in photos whose id starts with "none".
        func faces(_ photo: String) async throws -> [FaceDTO] {
            asked.append(photo)
            active += 1
            peak = max(peak, active)
            defer { active -= 1 }
            try await Task.sleep(for: isStuck ? .seconds(60) : .milliseconds(1))
            guard !photo.hasPrefix("none") else { return [] }
            let json = #"""
                {"id":"f","boundingBoxX1":40,"boundingBoxX2":60,"boundingBoxY1":40,"boundingBoxY2":60,
                 "imageWidth":100,"imageHeight":100,"person":{"id":"maya","name":"Maya"}}
                """#
            return [try ImmichCoding.decoder().decode(FaceDTO.self, from: Data(json.utf8))]
        }
    }

    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private let middle = CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2)

    private func positions(_ server: Server, saveEvery: Int = 200, isAllowed: Bool = true) throws -> FacePositions {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return FacePositions(
            folder: folder, saveEvery: saveEvery, isAllowed: { isAllowed }, ask: { try await server.faces($0) })
    }

    // MARK: Which photos

    @Test func onlyTheMonthsNearTheScreenAreAskedFor() {
        // Ten months with 100 photos each.
        let months = months(count: 10, photos: 100)
        let ids = FaceWindow.batches(months, around: [months[5].id]).flatMap { $0 }
        #expect(ids.count == 300)
        #expect(Set(ids.prefix(100)) == Set(months[5].assets.map(\.id)))
        #expect(Set(ids) == Set(months[4...6].flatMap(\.assets).map(\.id)))
        // The newest month has a neighbor on one side only.
        #expect(FaceWindow.batches(months, around: [months[9].id]).flatMap { $0 }.count == 200)
        #expect(FaceWindow.batches(months, around: [190001]).isEmpty)
    }

    @Test func smallMonthsReachFurtherInWholeMonths() {
        let months = months(count: 100, photos: 5)
        let batches = FaceWindow.batches(months, around: [months[50].id])
        #expect(batches.flatMap { $0 }.count == 150)
        #expect(batches.dropLast().allSatisfy { $0.count == 40 })
        #expect(Set(batches[0]) == Set(months[47...54].flatMap(\.assets).map(\.id)))
    }

    @Test func knownPositionsAndVideosAreLeftOut() {
        let timeline = PersonTimeline(assets: [
            photo("known", month: 1, day: 1, face: middle), photo("new", month: 1, day: 2),
            photo("clip", month: 1, day: 3, video: true),
            photo("old-video", month: 2, day: 1, video: true), photo("video", month: 2, day: 2, video: true),
        ])
        let months = timeline.years.flatMap(\.months)
        #expect(FaceWindow.batches(months, around: [202401]) == [["new", "video"]])
        #expect(FaceWindow.opening(timeline.assets) == ["new"])
        #expect(FaceWindow.opening([]).isEmpty)
    }

    // MARK: Asking and saving

    @Test func eachPhotoIsAskedForOnceAlsoAfterARestart() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let server = Server()
        let first = try positions(server)
        await first.lookUp(["a", "none", "b"], of: "maya")
        let known = first.known(for: "maya")
        #expect(Set(known.keys) == ["a", "none", "b"])
        #expect(known["a"]?.box.map { abs($0.midX - 0.5) < 0.001 && abs($0.width - 0.2) < 0.001 } == true)
        #expect(known["none"] == .init(box: nil))
        await first.lookUp(["b", "a", "c"], of: "maya")
        #expect(await server.asked.count == 4)
        await first.finishSaving()

        let second = try positions(server)
        await second.lookUp(["a", "none", "b", "c", "d"], of: "maya")
        #expect(await server.asked.count == 5)
        #expect(second.known(for: "maya").count == 5)
        #expect(second.known(for: "sam").isEmpty)
    }

    @Test func aFewAtATime() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let server = Server()
        await (try positions(server)).lookUp((0..<30).map(String.init), of: "maya")
        #expect(await server.asked.count == 30)
        #expect(await server.peak <= 4)
    }

    @Test(.timeLimit(.minutes(1))) func answersAreSavedOnTheWayAndWhenTheAskingStops() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let server = Server()
        let first = try positions(server, saveEvery: 10)
        await first.lookUp((0..<4).map(String.init), of: "maya")
        await server.setStuck(true)
        let task = Task { await first.lookUp((0..<50).map(String.init), of: "maya") }
        while await server.asked.count < 8 { try await Task.sleep(for: .milliseconds(5)) }
        task.cancel()
        await task.value
        await first.finishSaving()
        // Four were waiting for an answer, and no more were asked for.
        #expect(await server.asked.count == 8)
        await server.setStuck(false)
        let second = try positions(server)
        await second.load("maya")
        #expect(second.known(for: "maya").count == 4)
    }

    @Test func withoutThePermissionNothingIsAskedFor() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let server = Server()
        await (try positions(server, isAllowed: false)).lookUp(["a"], of: "maya")
        #expect(await server.asked.isEmpty)
    }

    // MARK: Nothing jumps

    @Test func photosOnScreenKeepThePositionTheyWereShownWith() async {
        let entries = [
            photo("shown", month: 1, day: 1), photo("other", month: 2, day: 1), photo("unknown", month: 3, day: 1),
        ]
        let answers: [String: FacePositions.Answer] = ["shown": .init(box: middle), "other": .init(box: middle)]
        let held = await PeopleStore.merge(answers, into: entries, keeping: [entries[0]])
        #expect(held.entries.map(\.faceBox) == [nil, middle, nil])
        #expect(held.withheld && held.faceCount == 2)
        let released = await PeopleStore.merge(answers, into: entries, keeping: [held.entries[1]])
        #expect(released.entries.map(\.faceBox) == [middle, middle, nil])
        #expect(!released.withheld)
    }

    private func months(count: Int, photos: Int) -> [PersonTimeline.Month] {
        PersonTimeline(
            assets: (0..<count).flatMap { month in
                (0..<photos).map {
                    photo("\(month)-\($0)", year: 2010 + month / 12, month: month % 12 + 1, day: $0 % 28 + 1)
                }
            }
        ).years.flatMap(\.months)
    }

    private func photo(
        _ id: String, year: Int = 2024, month: Int, day: Int, face: CGRect? = nil,
        video: Bool = false
    ) -> PersonAsset {
        PersonAsset(
            asset: Asset(
                id: id, fileCreatedAt: LocalClock.date(year: year, month: month, day: day), localOffsetHours: 0,
                isImage: !video, ratio: 1, isFavorite: false, isTrashed: false), faceBox: face)
    }
}
