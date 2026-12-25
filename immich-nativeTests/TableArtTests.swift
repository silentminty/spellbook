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
            Asset(
                id: "\(index)", fileCreatedAt: LocalClock.date(year: 2024), localOffsetHours: 0, isImage: true,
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

struct TableTrayTests {
    @Test func theTrayTurnsOnceAndStartsAgain() {
        #expect(TableArt.trayAngle(seconds: 0) == 0)
        #expect(abs(TableArt.trayAngle(seconds: TableArt.trayTurn / 4) - 90) < 0.001)
        #expect(abs(TableArt.trayAngle(seconds: TableArt.trayTurn * 3.5) - 180) < 0.001)
    }
}

struct TableRingTests {
    @Test func aPanoramaSlidesBackAndForthAndAlwaysCoversTheRing() {
        let strip = TableArt.RingStrip(ratio: 4, isSphere: false)
        #expect(!strip.wraps && strip.height == TableArt.ringBand && strip.width == 4 * TableArt.ringBand)
        for seconds in stride(from: 0.0, to: 90, by: 0.7) {
            let offsets = TableArt.ringOffsets(seconds: seconds, strip: strip)
            for offset in [offsets.near, offsets.far] {
                #expect(offset <= 0.001 && offset + strip.width >= TableArt.ringWidth - 0.001)
            }
        }
    }

    @Test func itStartsInTheMiddleAndTheTwoSidesMoveApart() {
        let strip = TableArt.RingStrip(ratio: 4, isSphere: false)
        let start = TableArt.ringOffsets(seconds: 0, strip: strip)
        #expect(start.near == start.far && start.near == -(strip.width - TableArt.ringWidth) / 2)
        let later = TableArt.ringOffsets(seconds: 1, strip: strip)
        #expect(later.near > start.near && later.far < start.far)
    }

    @Test func aWholeSphereGoesRoundWithTwoCopies() {
        let strip = TableArt.RingStrip(ratio: 2, isSphere: true)
        #expect(strip.wraps && strip.height > TableArt.ringBand)
        for seconds in stride(from: 0.0, to: 120, by: 0.9) {
            let offsets = TableArt.ringOffsets(seconds: seconds, strip: strip)
            for offset in [offsets.near, offsets.far] {
                #expect(offset <= 0.001 && offset >= -strip.width - 0.001)
            }
        }
    }

    @Test func aNarrowPictureStillHasSomethingToSlide() {
        #expect(TableArt.RingStrip(ratio: 1.5, isSphere: false).width > TableArt.ringWidth)
        #expect(TableArt.RingStrip(ratio: 0, isSphere: false).width > TableArt.ringWidth)
        #expect(!TableArt.RingStrip(ratio: 3, isSphere: true).wraps)
    }
}

struct TableWatchTests {
    @Test func theHandGoesOnceAroundFromFiveInTheMorning() {
        #expect(TableArt.watchAngle(minute: 300) == TableArt.watchRest)
        #expect(TableArt.watchAngle(minute: 720) == 0)
        #expect(TableArt.watchAngle(minute: 1080) == 90)
        #expect(TableArt.watchAngle(minute: 0) == 180)
        #expect(TableArt.watchAngle(minute: 299) == 254.75)
    }

    @Test func theMoonComesAtNight() {
        #expect(!TableArt.watchHasMoon(angle: TableArt.watchAngle(minute: 300)))
        #expect(!TableArt.watchHasMoon(angle: TableArt.watchAngle(minute: 1199)))
        #expect(TableArt.watchHasMoon(angle: TableArt.watchAngle(minute: 1200)))
        #expect(TableArt.watchHasMoon(angle: TableArt.watchAngle(minute: 299)))
    }

    @Test func photosMakeWayHalfwayToTheNext() {
        #expect(
            TableArt.watchChanges(minutes: [420, 540, 720]) == [
                TableArt.watchAngle(minute: 480), TableArt.watchAngle(minute: 630),
            ])
        #expect(TableArt.watchChanges(minutes: [420]).isEmpty)
        #expect(TableArt.watchChanges(minutes: []).isEmpty)
    }

    @Test func aLongerSweepTakesLonger() {
        #expect(TableArt.watchSweep(to: TableArt.watchRest) < TableArt.watchSweep(to: 0))
        #expect(TableArt.watchSweep(to: 0) < TableArt.watchSweep(to: 250))
        #expect(TableArt.watchSweep(to: 255) < 4)
    }
}

struct TableRouteTests {
    private let paper = CGRect(x: 30, y: 72, width: 240, height: 80)

    private func inside(_ point: CGPoint) -> Bool { paper.insetBy(dx: -0.001, dy: -0.001).contains(point) }

    @Test func noPlacesIsNoRoute() {
        #expect(TableArt.route([], in: paper).isEmpty)
    }

    @Test func onePlaceIsADotInTheMiddle() {
        let route = TableArt.route([GeoPoint(lat: 41.15, lon: -8.61)], in: paper)
        #expect(
            route.count == 1 && route.allSatisfy { abs($0.x - paper.midX) < 0.001 && abs($0.y - paper.midY) < 0.001 })
    }

    @Test func theRouteFillsThePaperAndKeepsNorthUp() throws {
        let route = TableArt.route([GeoPoint(lat: 0, lon: 0), GeoPoint(lat: 1, lon: 10)], in: paper)
        let first = try #require(route.first), last = try #require(route.last)
        #expect(abs(first.x - paper.minX) < 0.001 && abs(last.x - paper.maxX) < 0.001)
        #expect(last.y < first.y && route.allSatisfy(inside))
    }

    @Test func aBusyRouteKeepsItsEndsAndFewCorners() throws {
        let places = (0..<5000).map { i in
            GeoPoint(lat: 40 + 0.5 * sin(Double(i) / 90), lon: -8 + Double(i) / 2000 + 0.01 * sin(Double(i)))
        }
        let route = TableArt.route(places, in: paper)
        #expect(route.count > 2 && route.count <= TableArt.routeCorners && route.allSatisfy(inside))
        // The ends are still the trip's first and last places.
        let ends = TableArt.route([places[0], places[4999]], in: paper)
        #expect(route.first!.x < route.last!.x && ends.count == 2)
    }

    @Test func aRouteThatComesBackKeepsItsFarEnd() {
        let route = TableArt.route(
            [GeoPoint(lat: 0, lon: 0), GeoPoint(lat: 0, lon: 5), GeoPoint(lat: 0, lon: 0)], in: paper)
        #expect(route.count == 3 && abs(route[1].x - paper.maxX) < 0.001)
    }

    @Test func aTripAcrossTheDateLineStaysInOnePiece() {
        let route = TableArt.route([GeoPoint(lat: -17, lon: 179), GeoPoint(lat: -17.5, lon: -179.5)], in: paper)
        #expect(route.count == 2 && route[0].x < route[1].x && route.allSatisfy(inside))
    }
}
