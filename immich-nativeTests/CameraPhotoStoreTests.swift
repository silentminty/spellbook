import Foundation
import Testing
@testable import immich_native

nonisolated struct CameraPhotoStoreTests {
    actor Server {
        var requests: [MetadataSearchBody] = []
        var failed = false
        var items = ["old", "gone"]
        var active = 0
        var peak = 0

        func upload(_ ids: [String], fail: Bool = false) {
            items = ids
            failed = fail
        }

        func search(_ body: MetadataSearchBody) async throws -> SearchAssetsPageDTO {
            active += 1
            peak = max(peak, active)
            defer { active -= 1 }
            requests.append(body)
            try await Task.sleep(for: .milliseconds(5))
            if failed && body.cursor != nil { throw CocoaError(.fileReadUnknown) }
            if let pattern = body.filter.originalFileName?.like {
                let name = pattern == "-WA" ? "IMG-20240101-WA0001.jpg" : "WhatsApp Image 2024.jpg"
                return SearchAssetsPageDTO(items: [try dto(pattern, name: name)])
            }
            if body.cursor == nil {
                return SearchAssetsPageDTO(items: try items.map { try dto($0) }, nextCursor: "next")
            }
            return SearchAssetsPageDTO(items: [try dto("whatsapp"), try dto("-WA"), try dto("page2")])
        }

        private func dto(_ id: String, name: String = "") throws -> AssetDTO {
            let json = #"{"id":"\#(id)","originalFileName":"\#(name)","type":"IMAGE","fileCreatedAt":"2023-01-01T12:00:00Z"}"#
            return try ImmichCoding.decoder().decode(AssetDTO.self, from: Data(json.utf8))
        }
    }

    private func store(_ file: URL, _ server: Server) -> CameraPhotoStore {
        CameraPhotoStore(file: file, rest: .zero) { try await server.search($0) }
    }

    @Test func sharedPagedScanOverlapAndMonthlyReplacement() async throws {
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let server = Server()
        let list = store(file, server)
        let now = LocalClock.date(year: 2026)
        #expect(await list.cachedIDs() == nil)
        #expect(await server.requests.isEmpty)
        async let left = list.load(now: now)
        async let right = list.load(now: now)
        let both = try await (left, right)
        #expect(both.0 == ["old", "gone", "page2"] && both.1 == both.0)
        let first = await server.requests
        #expect(first.count == 4)
        #expect(await server.peak == 1)
        #expect(first.allSatisfy { $0.filter.make != nil && $0.filter.type?.eq == "IMAGE" && !$0.withExif && $0.size == 1000 })
        #expect(first.compactMap { $0.filter.originalFileName?.like } == ["whatsapp", "-WA"])
        #expect(first[1].cursor == "next")
        let reopened = store(file, server)
        #expect(try await reopened.load(now: now.addingTimeInterval(86_399)) == both.0)
        #expect(await server.requests.count == 4)
        await server.upload(["new"])
        let updated = try await reopened.load(now: now.addingTimeInterval(86_400))
        #expect(updated == ["old", "gone", "new", "page2"])
        let topUp = await server.requests.dropFirst(4)
        #expect(topUp.count == 4)
        #expect(topUp.allSatisfy { $0.filter.createdAt?.gte == now.addingTimeInterval(-172_800) })
        #expect(await reopened.cachedIDs(library: ["old", "new", "page2"]) == ["old", "new", "page2"])
        #expect(await store(file, server).cachedIDs() == ["old", "new", "page2"])
        let full = try await reopened.load(now: now.addingTimeInterval(30 * 86_400))
        #expect(full == ["new", "page2"])
        #expect(await server.requests.suffix(4).allSatisfy { $0.filter.createdAt == nil })
    }

    @Test func failedPageAndCancellationKeepTheLastCompleteResult() async throws {
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let listServer = Server()
        let list = store(file, listServer)
        let start = LocalClock.date(year: 2024)
        let old = try await list.load(now: start)
        let later = start.addingTimeInterval(86_400)
        await listServer.upload(["partial"], fail: true)
        await #expect(throws: CocoaError.self) { try await list.load(now: later) }
        #expect(await listServer.requests.count == 6)
        #expect(await store(file, listServer).cachedIDs() == old)
        await listServer.upload(["final"])
        let pending = Task { try await list.load(now: later) }
        while await listServer.requests.count == 6 { await Task.yield() }
        pending.cancel()
        await #expect(throws: CancellationError.self) { try await pending.value }
        #expect(await list.cachedIDs() == old)
        // The first page already arrived before the failure, so it isn't asked for again.
        let before = await listServer.requests.count
        #expect(try await list.load(now: later) == old.union(["partial"]))
        let resumed = await listServer.requests.dropFirst(before)
        #expect(resumed.first?.cursor == "next" && resumed.count == 3)
        #expect(await store(file, listServer).cachedIDs() == old.union(["partial"]))
    }

    @Test func aNewCallerDoesNotInheritACanceledLoad() async throws {
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let server = Server()
        let list = store(file, server)
        let now = LocalClock.date(year: 2026)
        let first = Task { try await list.load(now: now) }
        while await server.requests.isEmpty { await Task.yield() }
        await list.stop()
        #expect(try await list.load(now: now) == ["old", "gone", "page2"])
        _ = await first.result
        #expect(await server.peak == 1)
    }

    @Test func uploadTimeIsIndependentOfCaptureTime() throws {
        var filter = SearchFilterDTO()
        filter.createdAt = .init(gte: LocalClock.date(year: 2025))
        #expect(!filter.isEmpty)
        let data = try ImmichCoding.encoder().encode(filter)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: [String: String]])
        #expect(json["createdAt"]?["gte"]?.hasPrefix("2025-01-01") == true)
        #expect(json["takenAt"] == nil)
    }
}
