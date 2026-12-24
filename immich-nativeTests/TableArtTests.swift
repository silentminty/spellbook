import Testing
import Foundation
import CoreGraphics
@testable import immich_native

struct TableWakeTests {
    @Test func onlyALitObjectIsOpen() {
        for uncovered in [true, false] {
            for reduceMotion in [true, false] {
                #expect(TableWake(lit: false, uncovered: uncovered, reduceMotion: reduceMotion) == .asleep)
                #expect(TableWake(lit: true, uncovered: uncovered, reduceMotion: reduceMotion).isOpen)
            }
        }
    }

    @Test func aLitObjectMovesOnlyWhenNothingStopsIt() {
        #expect(TableWake(lit: true, uncovered: true, reduceMotion: false).moves)
        #expect(!TableWake(lit: true, uncovered: false, reduceMotion: false).moves)
        #expect(!TableWake(lit: true, uncovered: true, reduceMotion: true).moves)
    }
}

struct TableDialTests {
    @Test func theYearsStepEvenlyFromTheOldestToTheNewest() {
        #expect(TableArt.dialYears(2014...2026) == [2014, 2017, 2020, 2023, 2026])
        #expect(TableArt.dialYears(2020...2026) == [2020, 2022, 2024, 2026])
        #expect(TableArt.dialYears(2019...2026) == [2019, 2021, 2023, 2026])
    }

    @Test func thereAreNeverMoreThanFiveYears() {
        for span in 1...60 {
            let years = TableArt.dialYears(2000...(2000 + span))
            #expect(years.count <= 5 && years.first == 2000 && years.last == 2000 + span)
        }
    }

    @Test func aShortLibraryShowsEachYearOnce() {
        #expect(TableArt.dialYears(2024...2026) == [2024, 2025, 2026])
        #expect(TableArt.dialYears(2026...2026) == [2026])
    }

    @Test func theNeedleStandsByTheYear() {
        #expect(TableArt.dialX(year: 2014, in: 2014...2026) == 40)
        #expect(TableArt.dialX(year: 2020, in: 2014...2026) == 115)
        #expect(TableArt.dialX(year: 2026, in: 2014...2026) == 190)
    }

    @Test func theNeedleStaysOnTheDial() {
        #expect(TableArt.dialX(year: 1999, in: 2014...2026) == 40)
        #expect(TableArt.dialX(year: 2030, in: 2014...2026) == 190)
        #expect(TableArt.dialX(year: 2026, in: 2026...2026) == 115)
    }
}

struct TableGlobeTests {
    @Test func theMiddleOfTheGlobeShowsTheLongitude() {
        // With 360° over 360 points the globe is 180 wide, so its middle is 90 points from its left edge.
        for longitude in [-180.0, -97, 0, 12.5, 90, 179] {
            let offset = TableArt.globeOffset(longitude: longitude, worldWidth: 360)
            let shown = (Double(-offset) + 90).truncatingRemainder(dividingBy: 360) - 180
            #expect(abs(shown - longitude) < 0.001)
        }
    }

    @Test func theMapNeverRunsOut() {
        for longitude in stride(from: -720.0, through: 720, by: 7) {
            let offset = TableArt.globeOffset(longitude: longitude, worldWidth: 304)
            #expect(offset <= 0 && offset > -304)
        }
    }

    @Test func itTurnsEastwardAndComesRound() {
        #expect(TableArt.globeLongitude(rest: 10, seconds: 0) == 10)
        #expect(abs(TableArt.globeLongitude(rest: 10, seconds: TableArt.globeTurn / 4) - -80) < 0.001)
        #expect(abs(TableArt.globeLongitude(rest: 10, seconds: TableArt.globeTurn) - 10) < 0.001)
    }

    @Test func everyPhotoIsInOneLight() throws {
        let places = [(48.85, 2.35), (48.86, 2.36), (35.68, 139.69), (-33.86, 151.2)]
        let assets = places.enumerated().map { index, place in
            Asset(id: "\(index)", fileCreatedAt: LocalClock.date(year: 2024), localOffsetHours: 0, isImage: true,
                  ratio: 1, isFavorite: false, isTrashed: false, latitude: place.0, longitude: place.1)
        }
        let lights = TableArt.globeLights(try Atlas.Library(assets: assets))
        #expect(lights.count == 3)
        #expect(lights.reduce(0) { $0 + $1.count } == places.count)
    }
}

struct TableFanTests {
    @Test func theFanClosesTightAndOpensWide() {
        #expect(TableArt.fanAngle(month: 0, open: false) == -22)
        #expect(TableArt.fanAngle(month: 11, open: false) == 22)
        #expect(TableArt.fanAngle(month: 0, open: true) == -72)
        #expect(TableArt.fanAngle(month: 11, open: true) == 71)
    }
}
