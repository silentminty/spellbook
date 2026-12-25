import Foundation
import Testing
@testable import immich_native

nonisolated struct DaydreamRulesTests {
    private func photo(
        _ id: String, _ minute: Int, year: Int = 2020, city: String? = nil, favorite: Bool = false, offset: Double = 0
    ) -> Asset {
        let date = LocalClock.date(year: year).addingTimeInterval(Double(minute * 60))
        return Asset(
            id: id, fileCreatedAt: date, localOffsetHours: offset, isImage: true, ratio: 1,
            isFavorite: favorite, isTrashed: false, city: city)
    }

    private func day(_ assets: [Asset], recent: Set<String> = []) async throws -> [Asset] {
        var rng = SeededGenerator(seed: 13)
        return try await DaydreamRules.Library(assets).make(recent: recent, using: &rng) { _ in false }
    }

    @Test func savedDaysWaitForACompleteLibraryExceptForConfirmedRemovals() async {
        let saved = Date(timeIntervalSince1970: 1_000)
        let day = SavedDay(savedAt: saved, photoIDs: ["first", "second", "third"])
        let last = SavedDay(savedAt: saved, photoIDs: ["third"])
        let library = [photo("second", 900), photo("first", 400)]
        let partial = await SavedDay.resolve(
            [day, last], library: library, completeAsOf: nil, removed: [], favorites: [:])
        #expect(partial.days == [day, last])
        #expect(partial.photos[day.id]?.map(\.id) == ["first", "second"])
        // Another device can save a photo that this one hasn't listed yet.
        let older = await SavedDay.resolve(
            [day, last], library: library, completeAsOf: saved - 1, removed: [], favorites: [:])
        #expect(older.days == [day, last])
        let complete = await SavedDay.resolve(
            [day, last], library: library, completeAsOf: saved + 1, removed: [], favorites: [:])
        #expect(complete.days.map(\.photoIDs) == [["first", "second"]])
        let removed = await SavedDay.resolve(
            [day, last], library: [], completeAsOf: nil, removed: ["third"], favorites: [:])
        #expect(removed.days.map(\.photoIDs) == complete.days.map(\.photoIDs))
    }

    @Test func yearsUseSaveDatesAndStripsSpanTheWholeDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let ids = (0..<12).map(String.init)
        let a = SavedDay(savedAt: Date(timeIntervalSince1970: 0), photoIDs: ids)
        let b = SavedDay(savedAt: Date(timeIntervalSince1970: 1), photoIDs: ["single"])
        let c = SavedDay(savedAt: Date(timeIntervalSince1970: -1), photoIDs: ["third"])
        let years = SavedDay.byYear([a, c, b], calendar: calendar)
        #expect(years[1970] == [b, a])
        #expect(years[1969] == [c])
        #expect(a.strip.count == 6 && a.strip.first == "0" && a.strip.last == "11")
        #expect(b.strip == ["single"])
    }

    @Test func cameraMembershipAndExclusions() {
        var video = photo("video", 320), trash = photo("trash", 430), chat = photo("chat", 540)
        video.isImage = false
        trash.isTrashed = true
        chat.originalFileName = "IMG-20240101-WA0001.jpg"
        let assets = [video, trash, chat, photo("missing", 880), photo("ok", 990)]
        let library = DaydreamRules.Library(assets, cameraIDs: ["video", "trash", "chat", "ok"])
        #expect(library.parts.flatMap { $0 }.map(\.asset.id) == ["ok"])
        #expect(!DaydreamRules.Library(assets, cameraIDs: []).canMakeDay(minimum: 3))
    }

    @Test func twelveNinetyFiveMinutePartsInCaptureTime() async throws {
        #expect(DaydreamRules.part(299) == nil)
        #expect(DaydreamRules.part(300) == 0)
        #expect(DaydreamRules.part(394) == 0)
        #expect(DaydreamRules.part(395) == 1)
        #expect(DaydreamRules.part(1439) == 11)
        #expect(DaydreamRules.part(1440) == nil)
        var list = (0..<12).map { photo(String($0), 300 + $0 * 95, year: 2000 + $0) }
        list[0] = photo("0", 300, offset: -1)
        let result = try await day(list)
        #expect(result.map(\.id) == list.dropFirst().map(\.id))
        #expect(try await day([]).isEmpty)
        #expect(try await day([photo("only", 300)]).count == 1)
    }

    @Test func strictNeighborsEvenAcrossEmptyParts() async throws {
        let photos = [
            photo("first", 370, city: "Town"), photo("close", 409, year: 2021),
            photo("same place", 410, year: 2021, city: "TOWN"), photo("same day", 540),
            photo("same year", 670 + 1440), photo("no place", 800, year: 2022),
        ]
        #expect(try await day(photos).map(\.id) == ["first", "no place"])
        #expect(try await day([photos[0], photo("exactly", 410, year: 2021, city: "Elsewhere")]).count == 2)
    }

    @Test func allPartsFillWhenTimesAndYearsAllowIt() async throws {
        let assets = (0..<12).map { photo(String($0), 300 + $0 * 95, year: 2010 + $0) }
        #expect(try await day(assets).map(\.id) == assets.map(\.id))
        let favorite = photo("fav", 301, favorite: true)
        #expect(try await day([assets[0], favorite]).first?.id == "fav")
    }

    @Test func newYearsThenFreshFavoritesAndRecentLast() async throws {
        let first = photo("a", 300), second = photo("b", 400, year: 2021)
        let repeatYear = photo("repeat", 500, favorite: true)
        let freshYear = photo("new", 501, year: 2022)
        #expect(try await day([first, second, repeatYear, freshYear]).last?.id == "new")
        #expect(try await day([first, second, repeatYear]).count == 3)
        let favorite = photo("heart", 300, favorite: true)
        #expect(try await day([first, favorite]).first?.id == "heart")
        #expect(try await day([first, favorite], recent: ["heart"]).first?.id == "a")
        #expect(try await day([favorite], recent: ["heart"]).first?.id == "heart")
    }

    @Test func paperStopsAtThreeAndSkipsThatPart() async throws {
        actor Checks {
            var ids: [String] = []
            func paper(_ id: String) -> Bool { ids.append(id); return id != "keep" }
        }
        let checks = Checks()
        let photos = (0..<9).map { photo(String($0), 340) } + [photo("keep", 510)]
        var rng = SeededGenerator(seed: 2)
        let result = try await DaydreamRules.Library(photos).make(recent: [], using: &rng) {
            await checks.paper($0.id)
        }
        #expect(result.map(\.id) == ["keep"])
        let tried = await checks.ids
        #expect(tried.count == 4 && Set(tried).count == 4)
    }

    @Test func homeMinimumAndPeopleMinimum() {
        let list = (0..<6).map { photo(String($0), 300 + $0 * 100, year: 2010 + $0 % 3) }
        #expect(DaydreamRules.availability(of: list).isAvailable)
        #expect(!DaydreamRules.availability(of: Array(list.prefix(5))).isAvailable)
        #expect(!DaydreamRules.availability(of: (0..<12).map { photo(String($0), 300 + $0 * 95) }).isAvailable)
        #expect(
            !DaydreamRules.availability(of: (0..<6).map { photo(String($0), 300 + $0 * 95, year: 2010 + $0 % 2) })
                .isAvailable)
        #expect(DaydreamRules.Library(Array(list.prefix(3))).canMakeDay(minimum: 3))
        #expect(!DaydreamRules.Library(Array(list.prefix(2))).canMakeDay(minimum: 3))
        #expect(SpellLore.emblem(.impossibleDay) == "sun.horizon.fill")
    }

    @Test func reserveTheOnlyYearAvailableLater() async throws {
        let assets = [
            photo("favorite", 310, favorite: true), photo("unused", 315, year: 2018),
            photo("middle", 450, year: 2021), photo("last", 560),
        ]
        #expect(try await day(assets).map(\.id) == ["unused", "middle", "last"])
    }

    @Test func randomTiesCanPickEitherPhoto() async throws {
        let library = DaydreamRules.Library([photo("a", 300), photo("b", 301)])
        var ids: Set<String> = []
        for seed in 0..<20 {
            var rng = SeededGenerator(seed: UInt64(seed))
            let photos = try await library.make(recent: [], using: &rng) { _ in false }
            ids.formUnion(photos.map(\.id))
        }
        #expect(ids == ["a", "b"])
    }

    @Test func aFavoriteCannotBlockTheOnlySixPhotoDay() async throws {
        let later = (1..<6).map { photo(String($0), 300 + $0 * 95, year: 2010 + $0) }
        let library = DaydreamRules.Library([photo("late", 390, favorite: true), photo("early", 305)] + later)
        #expect(library.canMakeDay(minimum: 6))
        var rng = SeededGenerator(seed: 7)
        let day = try await library.make(minimum: 6, recent: [], using: &rng) { _ in false }
        #expect(day.first?.id == "early" && day.count == 6)
    }

    @Test func oneTownWithManyPhotosFailsQuickly() {
        let assets = (0..<100_000).map { photo(String($0), 300 + $0 % 1140, year: 2005 + $0 % 20, city: "Town") }
        let started = ContinuousClock.now
        #expect(!DaydreamRules.availability(of: assets).isAvailable)
        #expect(ContinuousClock.now - started < .seconds(15))
    }

    @Test func aFailedCheckAbortsTheDraw() async {
        var rng = SeededGenerator(seed: 7)
        do {
            _ = try await DaydreamRules.Library([photo("a", 300)]).make(recent: [], using: &rng) { _ in
                throw CocoaError(.fileReadUnknown)
            }
            Issue.record("A failed check must not accept an unchecked image")
        } catch {
            #expect(error is CocoaError)
        }
    }

    @Test func horizonAndClockAgreeAcrossSkippedParts() {
        let track = DaydreamTrack(minutes: [303, 420, 900, 1439])
        #expect(track.position(at: 300) == 0)
        #expect(track.position(at: 1440) == 3)
        #expect(track.position(at: 660) == 1.5)
        #expect(track.minute(at: 1.5) == 660)
        for minute in 303...1439 {
            let roundTrip = track.minute(at: track.position(at: Double(minute)))
            #expect(abs(roundTrip - Double(minute)) < 0.0001)
        }
        #expect(DaydreamTrack.fraction(300) == 0)
        #expect(DaydreamTrack.fraction(1440) == 1)
        #expect(DaydreamTrack.time(720) == "12:00")
        #expect(DaydreamTrack.time(965) == "4:05")
        #expect(DaydreamTrack.sky(minute: 720).top == 0x2F8FE0)
    }

    @Test func additionsUseTheAnchorCameraListAndOnlyMode() {
        let entries = (0..<6).map { i in
            PersonAsset(
                asset: photo(String(i), i == 5 ? 299 : 360 + 120 * i),
                otherNamedPersonIDs: i < 2 ? ["b", "c", "d"] : ["b", "c"])
        }
        let ids = Set(entries.map(\.id))
        var pick = PersonTimeline.Together(ids: ["a", "b"])
        #expect(DaydreamTrack.additions(to: pick, entries: entries, cameraIDs: ids) == ["c"])
        pick.only = true
        #expect(DaydreamTrack.additions(to: pick, entries: entries, cameraIDs: ids) == ["c"])
        #expect(DaydreamTrack.additions(to: pick, entries: entries, cameraIDs: ids.subtracting(["3"])).isEmpty)
        pick.ids = ["a"]
        #expect(DaydreamTrack.additions(to: pick, entries: entries, cameraIDs: ids).isEmpty)
    }

    @Test func midnightThroughFiveAndTileChanges() {
        let calendar = LocalClock.calendar
        let midnight = LocalClock.date(year: 2026, day: 2)
        let photos = [photo("first", 300), photo("second", 401), photo("last", 1439)]
        for minute in [0, 1, 299] {
            let now = midnight.addingTimeInterval(Double(minute * 60))
            #expect(DaydreamRules.closestIndex(in: photos, at: now, calendar: calendar) == 2)
            #expect(
                DaydreamRules.nextChange(in: photos, after: now, calendar: calendar)
                    == midnight.addingTimeInterval(18000))
            #expect(DaydreamRules.dayStart(now, calendar: calendar) == midnight.addingTimeInterval(-68400))
        }
        let five = midnight.addingTimeInterval(18000)
        #expect(DaydreamRules.dayStart(five, calendar: calendar) == five)
        #expect(DaydreamRules.closestIndex(in: photos, at: five, calendar: calendar) == 0)
        let change = five.addingTimeInterval(51 * 60)
        #expect(DaydreamRules.nextChange(in: photos, after: five, calendar: calendar) == change)
        #expect(DaydreamRules.closestIndex(in: photos, at: change, calendar: calendar) == 1)
        #expect(DaydreamRules.closestIndex(in: [], at: five) == nil)
    }

    @Test func tileLightFollowsTheUpperEllipseAcrossMidnight() {
        let dawn = DaydreamTile.light(at: 390)
        #expect(dawn.sun && dawn.x == 0 && dawn.y == 1)
        let noon = DaydreamTile.light(at: 765)
        #expect(noon.sun && abs(noon.x - 0.5) < 0.000001 && noon.y == 0)
        #expect(DaydreamTile.light(at: 1139).x > 0.999)
        let dusk = DaydreamTile.light(at: 1140)
        #expect(!dusk.sun && dusk.x == 0 && dusk.y == 1)
        let midnight = DaydreamTile.light(at: 0)
        #expect(!midnight.sun && midnight.x > DaydreamTile.light(at: 1439).x)
        let peak = DaydreamTile.light(at: 45)
        #expect(!peak.sun && abs(peak.x - 0.5) < 0.000001 && peak.y == 0)
        let beforeDawn = DaydreamTile.light(at: 389)
        #expect(!beforeDawn.sun && beforeDawn.x > 0.999)
    }

    @Test func tileUsesCaptureTimeAndSpeaksThePlaceOnlyWhenKnown() {
        let title = DaydreamTile.Title(photo("a", 905, year: 2024, city: " Sedona ", offset: 1))
        #expect(title.kicker == "4:05 PM, 2024")
        #expect(title.spoken == "4:05 PM, Sedona, 2024")
        #expect(DaydreamTile.Title(photo("b", 305)).spoken == "5:05 AM, 2020")
        #expect(DaydreamTile.Title(photo("c", 720)).kicker == "12:00 PM, 2020")
    }

    @Test func tileWakesForTheNextPhotoOrMorningEvenWithoutPhotos() {
        let calendar = LocalClock.calendar
        let midnight = LocalClock.date(year: 2026, day: 2)
        let reset = midnight.addingTimeInterval(5 * 3600)
        let photos = [photo("first", 300), photo("last", 401)]
        let midpoint = reset.addingTimeInterval(51 * 60)
        #expect(DaydreamTile.nextUpdate(in: [], after: midnight, calendar: calendar) == reset)
        #expect(DaydreamTile.nextUpdate(in: photos, after: reset, calendar: calendar) == midpoint)
        #expect(
            DaydreamTile.nextUpdate(in: photos, after: midpoint, calendar: calendar) == reset.addingTimeInterval(86400))
    }
}
