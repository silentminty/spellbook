import Foundation
import Testing
@testable import immich_native

struct SpellPaletteTests {
    private let today = LocalClock.date(year: 2026, month: 7, day: 14)

    // Solid-color thumbhashes with zero AC coefficients.
    private var grey: String { solidHash(lightness: 32, blueYellow: 32, redGreen: 32) }
    private var colorful: String { solidHash(lightness: 21, blueYellow: 47, redGreen: 63) }

    @Test func monthStatesInJanuaryMidyearAndPastYears() throws {
        let jan = asset("jan", "2026-01-01T10:00:00Z")
        let july = asset("july", "2026-07-14T10:00:00Z")
        let older = asset("older", "2025-10-02T10:00:00Z")
        let assets = [older, july, jan]

        let january = SpellPalette.build(assets, year: 2026, today: LocalClock.date(year: 2026, day: 15))
        #expect(january.months.count == 12)
        #expect(try painted(january, month: 1).assets == [jan])
        #expect(january.months.dropFirst().allSatisfy { if case .ahead = $0 { true } else { false } })

        let midyear = SpellPalette.build(assets, year: 2026, today: today)
        #expect(try painted(midyear, month: 7).assets == [july])
        #expect(midyear.months[1..<6].allSatisfy { if case .empty = $0 { true } else { false } })
        #expect(midyear.months.suffix(5).allSatisfy { if case .ahead = $0 { true } else { false } })

        let past = SpellPalette.build(assets, year: 2025, today: today)
        #expect(past.months.count == 12)
        #expect(try painted(past, month: 10).assets == [older])
        #expect(past.months.filter { if case .empty = $0 { true } else { false } }.count == 11)
    }

    @Test func paintedMonthKeepsSortedAssetsFavoriteCountAndTwoTopCities() throws {
        let assets = [
            asset("old", "2026-03-01T12:00:00Z", favorite: true, city: "Porto"),
            asset("new", "2026-03-04T12:00:00Z", city: "Lisbon"),
            asset("recent", "2026-03-03T12:00:00Z", favorite: true, city: "Lisbon"),
            asset("other", "2026-03-02T12:00:00Z", city: "Sintra"),
            asset("unknown", "2026-03-01T11:00:00Z"),
        ]
        let month = try painted(SpellPalette.build(assets, year: 2026, today: today), month: 3)
        #expect(month.assets.map(\.id) == ["new", "recent", "other", "old", "unknown"])
        #expect(month.count == 5)
        #expect(month.favoriteCount == 2)
        #expect(month.topCities == ["Lisbon", "Porto"])
    }

    @Test func mostColorfulFavoriteWinsAndTiesUseNewestCapture() throws {
        let older = asset("older", "2026-07-01T10:00:00Z", favorite: true, hash: colorful)
        let newestColorfulFavorite = asset("winner", "2026-07-02T10:00:00Z", favorite: true, hash: colorful)
        let greyFavorite = asset("grey", "2026-07-03T10:00:00Z", favorite: true, hash: grey)
        let missing = asset("missing", "2026-07-04T10:00:00Z", favorite: true)
        let invalid = asset("invalid", "2026-07-05T10:00:00Z", favorite: true, hash: "invalid")
        let nonFavorite = asset("nonfavorite", "2026-07-06T10:00:00Z", hash: colorful)
        let assets = [greyFavorite, missing, nonFavorite, invalid, older, newestColorfulFavorite]
        let month = try painted(SpellPalette.build(assets, year: 2026, today: today), month: 7)
        #expect(month.standout.asset == newestColorfulFavorite)
        #expect(month.standout.reason == .favorite)

        let withGreyFavorite = SpellPalette.build([nonFavorite, greyFavorite], year: 2026, today: today)
        #expect(try painted(withGreyFavorite, month: 7).standout.asset == greyFavorite)
    }

    @Test func busiestLocalDaySuppliesStandoutWhenFavoritesHaveNoHash() throws {
        let assets = [
            asset("earlier", "2026-04-01T23:00:00Z", offset: 2, hash: colorful),
            asset("greyer", "2026-04-02T20:00:00Z", hash: grey),
            asset("winner", "2026-04-02T21:00:00Z", hash: colorful),
            asset("later", "2026-04-03T21:00:00Z", hash: colorful),
            asset("favorite", "2026-04-03T22:00:00Z", favorite: true),
        ]
        let month = try painted(SpellPalette.build(assets, year: 2026, today: today), month: 4)
        #expect(month.standout.asset.id == "winner")
        #expect(month.standout.reason == .busiestDay(LocalClock.date(year: 2026, month: 4, day: 2)))
    }

    @Test func busiestDayTiesUseTheLaterDay() throws {
        let assets = [
            asset("earlier", "2026-04-02T20:00:00Z", hash: colorful),
            asset("later", "2026-04-03T20:00:00Z", hash: grey),
        ]
        let year = SpellPalette.build(assets, year: 2026, today: today)
        let laterDay = LocalClock.date(year: 2026, month: 4, day: 3)
        #expect(try painted(year, month: 4).standout.reason == .busiestDay(laterDay))
        #expect(year.stats.busiestDay == SpellPalette.Day(date: laterDay, count: 1))
    }

    @Test func daysWithoutDecodableHashesFallBackWithinTheMonthOrUseNeutral() throws {
        let usable = asset("usable", "2026-03-01T12:00:00Z", hash: colorful)
        let invalid = asset("invalid", "2026-03-02T11:00:00Z", favorite: true, hash: "invalid")
        let newest = asset("newest", "2026-03-02T12:00:00Z")
        let withHash = SpellPalette.build([invalid, newest, usable], year: 2026, today: today)
        let withHashPick = try painted(withHash, month: 3).standout
        #expect(withHashPick.asset == usable)
        #expect(withHashPick.reason == .busiestDay(LocalClock.date(year: 2026, month: 3)))

        let withoutHash = SpellPalette.build([invalid, newest], year: 2026, today: today)
        let withoutHashPick = try painted(withoutHash, month: 3).standout
        #expect(withoutHashPick.asset == newest)
        #expect(withoutHashPick.reason == .newest)
        #expect(withoutHashPick.colors == SpellPalette.neutralColors)
    }

    @Test func greyStandoutUsesItsOwnColorsAndAmbientStillUsesTheCuratedPalette() throws {
        let rgba = try #require(Thumbhash.decode(base64: grey))
        let neutral = try #require(rgba.pixels.first)
        let packed = UInt32(neutral) << 16 | UInt32(rgba.pixels[1]) << 8 | UInt32(rgba.pixels[2])
        let year = SpellPalette.build([asset("grey", "2026-01-01T12:00:00Z", hash: grey)], year: 2026, today: today)
        #expect(try painted(year, month: 1).standout.colors == Array(repeating: packed, count: 3))
        #expect(Palette.muted.contains(Palette.extract(rgba).colors.map(MonthColors.hex(of:))))
    }

    @Test func rawColorsKeepThreeDominantHuesAtTheirOriginalBrightness() {
        let rgba = Thumbhash.RGBA(
            width: 6, height: 1,
            pixels: [
                64, 0, 0, 255, 64, 0, 0, 255, 64, 0, 0, 255,
                0, 64, 0, 255, 0, 64, 0, 255, 0, 0, 64, 255,
            ])
        #expect(Palette.photoColors(rgba) == [0x400000, 0x004000, 0x000040])
    }

    @Test func statsIncludeAllMediaAndTheStreakCrossesAMonthBoundary() {
        let assets = [
            asset("photo", "2026-01-30T12:00:00Z", favorite: true, city: "Lisbon", country: "Portugal"),
            asset("live", "2026-01-31T12:00:00Z", favorite: true, live: true, city: "Lisbon", country: "Portugal"),
            asset("video", "2026-02-01T10:00:00Z", video: true, duration: 80000, city: "Paris", country: "France"),
            asset("video-2", "2026-02-01T11:00:00Z", video: true, duration: 4000),
            asset("video-3", "2026-02-01T12:00:00Z", video: true),
            asset("other", "2026-02-03T12:00:00Z", city: "", country: ""),
            asset("trash", "2026-02-02T12:00:00Z", favorite: true, trashed: true, city: "Oslo", country: "Norway"),
        ]
        let stats = SpellPalette.build(assets, year: 2026, today: today).stats
        #expect(stats.count == 6 && stats.photoCount == 3 && stats.videoCount == 3)
        #expect(stats.videoDurationMs == 84000)
        #expect(stats.favoriteCount == 2)
        #expect(stats.cityCount == 2 && stats.countryCount == 2)
        #expect(stats.busiestDay == SpellPalette.Day(date: LocalClock.date(year: 2026, month: 2), count: 3))
        #expect(stats.longestStreak == 3)
    }

    @Test func firstCountryMeansTheEarliestCountryNeverCapturedInPastYears() {
        let assets = [
            asset("later-new", "2026-02-03T12:00:00Z", country: "France"),
            asset("earlier-new", "2026-02-02T12:00:00Z", country: "Portugal"),
            asset("visited", "2026-02-01T12:00:00Z", country: "Canada"),
            asset("trashed-old", "2025-01-01T12:00:00Z", trashed: true, country: "Portugal"),
            asset("old", "2022-01-02T12:00:00Z", country: "Canada"),
        ]
        let year = SpellPalette.build(assets, year: 2026, today: today)
        #expect(year.stats.first == .newCountry("Portugal"))
        #expect(year.availableYears == [2026, 2022])
    }

    @Test func comparisonUsesTheSameLocalSpanAndPastYearsUseTheWholeYear() {
        let assets = [
            asset("first", "2026-01-01T12:00:00Z", country: "Canada"),
            asset("second", "2026-07-13T23:00:00Z", offset: 2),
            asset("after", "2025-07-14T23:00:00Z", offset: 2),
            asset("last-year", "2025-07-14T23:00:00Z", country: "Canada"),
            asset("two-years-ago", "2024-09-01T12:00:00Z", country: "Canada"),
        ]
        let current = SpellPalette.build(assets, year: 2026, today: today)
        #expect(current.stats.first == .change(previousYear: 2025, percent: 100))

        let past = SpellPalette.build(assets, year: 2025, today: today)
        #expect(past.stats.first == .change(previousYear: 2024, percent: 100))
    }

    @Test func comparisonIsAbsentWithoutPreviousYearCapturesInTheSpan() {
        let assets = [asset("current", "2026-02-01T12:00:00Z"), asset("previous", "2025-07-15T12:00:00Z")]
        #expect(SpellPalette.build(assets, year: 2026, today: today).stats.first == nil)
        let empty = SpellPalette.build([], year: 2026, today: today)
        #expect(empty.availableYears.isEmpty && empty.stats.count == 0)
        #expect(empty.stats.busiestDay == nil && empty.stats.longestStreak == 0 && empty.stats.first == nil)
    }

    @Test func localYearDrivesMonthPlacementYearPickerAndAvailability() throws {
        let jan = asset("jan", "2025-12-31T23:00:00Z", offset: 3)
        let dec = asset("dec", "2026-01-01T00:30:00Z", offset: -2)
        let trash = asset("trash", "2026-01-01T12:00:00Z", trashed: true)
        let year = SpellPalette.build([jan, dec, trash], year: 2026, today: today)
        #expect(try painted(year, month: 1).assets == [jan])
        #expect(year.stats.count == 1)
        #expect(year.availableYears == [2026, 2025])

        #expect(SpellID.colorOfYear.title == "Palette" && SpellID.colorOfYear.rawValue == "color-of-year")
        let unavailable = Spells.availability(.colorOfYear, assets: [dec, trash], namedPeopleCount: 0, today: today)
        #expect(unavailable == .unavailable("Needs a photo from this year"))
        #expect(Spells.availability(.colorOfYear, assets: [jan], namedPeopleCount: 0, today: today) == .available)
    }

    @Test func photoStripStartsWithTheStandoutAndSpansTheMonth() throws {
        let assets = (1...11).map { day in
            asset(String(day), String(format: "2026-07-%02dT12:00:00Z", day), favorite: day == 5, hash: colorful)
        }
        let page = SpellPalette.build(assets, year: 2026, today: today)
        #expect(PalettePageLayout.photoStrip(for: try painted(page, month: 7)).map(\.id) == ["5", "11", "8", "4", "1"])

        let shortMonth = SpellPalette.build(Array(assets.prefix(2)), year: 2026, today: today)
        #expect(PalettePageLayout.photoStrip(for: try painted(shortMonth, month: 7)).map(\.id) == ["2", "1"])
    }

    @Test func homeLineShowsThisYearsCount() {
        let today = LocalClock.date(year: 2026, month: 7, day: 10)
        let portugal = [asset("a", "2026-03-01T10:00:00.000Z", country: "Portugal")]
        #expect(
            SpellSubtitle.paletteLine(palette: SpellPalette.build(portugal, year: 2026, today: today), today: today)
                == "1 photo")
        let plain = [asset("b", "2026-03-01T10:00:00.000Z"), asset("c", "2026-04-01T10:00:00.000Z")]
        #expect(
            SpellSubtitle.paletteLine(palette: SpellPalette.build(plain, year: 2026, today: today), today: today)
                == "2 photos")
        #expect(SpellSubtitle.yearFirst(.change(previousYear: 2025, percent: 12)) == "+12% vs 2025")
        #expect(SpellSubtitle.yearFirst(.change(previousYear: 2025, percent: -8)) == "-8% vs 2025")
        #expect(SpellSubtitle.paletteLine(palette: nil, today: today) == "2026")
    }

    private func painted(_ year: SpellPalette, month: Int) throws -> SpellPalette.PaintedMonth {
        let value: SpellPalette.PaintedMonth?
        if case let .painted(painted) = year.months[month - 1] { value = painted } else { value = nil }
        return try #require(value)
    }

    private func solidHash(lightness: Int, blueYellow: Int, redGreen: Int) -> String {
        let header = lightness | (blueYellow << 6) | (redGreen << 12)
        let bytes = [
            UInt8(truncatingIfNeeded: header), UInt8(truncatingIfNeeded: header >> 8), UInt8(header >> 16), 7, 0,
        ]
        return Data(bytes + Array(repeating: 0, count: 19)).base64EncodedString()
    }

    private func asset(
        _ id: String, _ utc: String, offset: Double = 0, favorite: Bool = false, hash: String? = nil,
        live: Bool = false, video: Bool = false, duration: Int? = nil, trashed: Bool = false,
        city: String? = nil, country: String? = nil
    ) -> Asset {
        Asset(
            id: id, fileCreatedAt: ImmichCoding.parseDate(utc)!, localOffsetHours: offset, isImage: !video, ratio: 1,
            durationMs: duration, livePhotoVideoId: live ? "live-\(id)" : nil,
            isFavorite: favorite, isTrashed: trashed, thumbhash: hash, city: city, country: country)
    }
}
