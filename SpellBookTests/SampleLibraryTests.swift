import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import SpellBook

/// The sample photos answer like a server, and every spell has something to show on any day.
struct SampleLibraryTests {
    private let client = ImmichClient(server: SampleLibrary.server, apiKey: "samples")

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        LocalClock.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 9))!
    }

    private func assets(_ server: SampleServer) async throws -> [Asset] {
        func get<T: Decodable>(_ path: String, as: T.Type) async throws -> T {
            let url = URL(string: SampleLibrary.server.absoluteString + "/api" + path)!
            return try ImmichCoding.decoder().decode(T.self, from: try await server.data(for: URLRequest(url: url)).0)
        }
        var all: [Asset] = []
        for month in try await get("/timeline/buckets", as: [TimeBucketDTO].self) {
            let photos = try await get("/timeline/bucket?timeBucket=\(month.timeBucket)", as: TimeBucketAssetsDTO.self)
            #expect(photos.id.count == month.count)
            all += TimelineAdapter.assets(from: photos)
        }
        return all
    }

    @Test func everyFileIsInTheApp() {
        let library = SampleLibrary()
        #expect(library.items.count > 100)
        #expect(Set(library.items.map(\.id)).count == library.items.count)
        for item in library.items {
            #expect(SampleLibrary.photoFile(item.id) != nil, "\(item.id)")
            if item.video != nil { #expect(SampleLibrary.clipFile(item.id) != nil, "\(item.id)") }
            if item.live == true { #expect(SampleLibrary.clipFile(item.id + "-live") != nil, "\(item.id)") }
            if let place = item.place { #expect(library.places[place] != nil, "\(item.id)") }
            if let person = item.person { #expect(library.people.contains(person), "\(item.id)") }
        }
    }

    /// Only the picture itself may be public: no location, camera or time in the files.
    @Test func filesHaveNoMetadata() throws {
        for item in SampleLibrary().items {
            let url = try #require(SampleLibrary.photoFile(item.id))
            let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
            let all = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
            #expect(all?[kCGImagePropertyGPSDictionary as String] == nil, "\(item.id)")
            let exif = all?[kCGImagePropertyExifDictionary as String] as? [String: Any]
            #expect(exif?[kCGImagePropertyExifDateTimeOriginal as String] == nil, "\(item.id)")
        }
    }

    @Test(arguments: [(2026, 12, 27), (2027, 1, 2), (2027, 6, 30), (2028, 2, 29), (2029, 9, 16)])
    func everySpellHasPhotos(year: Int, month: Int, day: Int) async throws {
        let now = self.day(year, month, day)
        let photos = try await assets(SampleServer(now: now))
        #expect(photos.allSatisfy { $0.localDate <= now })
        // Only a leap day has no photos from earlier years: most years don't have it.
        let isLeapDay = month == 2 && day == 29
        // Wide world waits for the list of photos with camera details, which all of these have.
        let wide = WideWorldRules.candidates(in: photos)
        #expect(WideWorldRules.places(wide, cameraIDs: Set(photos.map(\.id))).count >= 4)
        for spell in SpellID.activeOrder where spell != .wideWorld && !(isLeapDay && spell == .yearsAgoToday) {
            let availability = Spells.availability(spell, assets: photos, namedPeopleCount: 5, today: now)
            #expect(availability.isAvailable, "\(spell): \(availability.reason ?? "")")
        }
        if !isLeapDay { #expect(Spells.yearsAgoToday(photos, today: now).count >= 5) }
    }

    @Test func signsInAndHasEveryPermission() async throws {
        #expect(try await client.ping())
        #expect(try await client.me() == SampleLibrary.user)
        _ = try await client.features()
        let permissions = await client.permissionStatus()
        #expect(permissions.values.allSatisfy { $0 == .granted })
        #expect(try await !client.timeBuckets().isEmpty)
    }

    @Test func favoritesAndTrashWorkUntilTheNextTime() async throws {
        let count = try await client.timeBuckets().reduce(0) { $0 + $1.count }
        try await client.setFavorite(["ant"], true)
        #expect(try await client.asset("ant").isFavorite)
        try await client.delete(["ant", "fireweed"], force: false)
        #expect(try await client.timeBuckets().reduce(0) { $0 + $1.count } == count - 2)
        #expect(try await client.timeBuckets(trashed: true).reduce(0) { $0 + $1.count } == 2)
        #expect(try await client.restore(["ant"]) == 1)
        #expect(try await client.emptyTrash() == 1)
        #expect(try await client.timeBuckets().reduce(0) { $0 + $1.count } == count - 1)

        let next = ImmichClient(server: SampleLibrary.server, apiKey: "samples")
        #expect(try await next.timeBuckets().reduce(0) { $0 + $1.count } == count)
        #expect(try await !next.asset("ant").isFavorite)
    }

    @Test func picturesClipsAndOriginals() async throws {
        let small = try await client.data(
            client.thumbnailPath("fireweed"), query: [URLQueryItem(name: "size", value: "thumbnail")])
        let large = try await client.data(
            client.thumbnailPath("fireweed"), query: [URLQueryItem(name: "size", value: "preview")])
        #expect(!small.isEmpty && small.count < large.count)
        let original = try await client.download("/assets/fireweed/original")
        defer { try? FileManager.default.removeItem(at: original.url) }
        #expect(original.name == "fireweed.heic")
        let clip = await VideoPlayerFactory.asset(for: client.videoURL("rose-live"), client: client)
        #expect(clip.url.isFileURL)
        #expect(try await clip.load(.isPlayable))
        await #expect(throws: ImmichError.self) { try await client.data("/assets/nothing/thumbnail") }
    }

    @Test func peopleAndFaces() async throws {
        let people = try await client.people(page: 1).people
        #expect(people.count == 5)
        for person in people {
            #expect(try await client.personStatistics(person.id) > 0)
            #expect(try await !client.data("/people/\(person.id)/thumbnail").isEmpty)
            var filter = SearchFilterDTO()
            filter.personIds = .init(all: [person.id])
            let photos = try await client.metadataSearchAll(filter: filter, withPeople: true)
            #expect(photos.allSatisfy { $0.people?.first?.id == person.id })
            let photo = try #require(photos.first)
            let face = try #require(try await client.faces(assetId: photo.id).first)
            #expect(CGRect(x: 0, y: 0, width: 1, height: 1).contains(face.unitRect))
        }
    }

    @Test func search() async throws {
        let found = try await client.smartSearch(SmartSearchBody(query: "glaciers in Alaska", size: 5)).items
        #expect(found.count == 5 && found.allSatisfy { $0.id.hasPrefix("glacier") })
        #expect(try await client.smartSearch(SmartSearchBody(query: "bicycle")).items.isEmpty)
        let like = try await client.smartSearch(SmartSearchBody(queryAssetId: "northern-lights")).items
        #expect(like.first?.id == "northern-lights" && like.count > 5)

        let paged = try await client.metadataSearchAll(filter: SearchFilterDTO(), pageSize: 30)
        #expect(paged.count == (try await client.timeBuckets().reduce(0) { $0 + $1.count }))
        #expect(Set(paged.map(\.id)).count == paged.count)
        #expect(try await client.suggestions("state").contains("Alaska"))
        #expect(try await client.suggestions("city", state: "Maine") == ["Bar Harbor"])
        #expect(try await client.reverseGeocode(lat: 27.3, lon: -82.5)?.city == "Sarasota")
        #expect(try await client.stack("sunset-at-smoky-mountain").assets.count == 2)
        // A photo on this phone is never taken for one of these.
        #expect(try await client.assetIDs(withChecksums: ["x"], ownedBy: SampleLibrary.user.id).isEmpty)
    }
}
