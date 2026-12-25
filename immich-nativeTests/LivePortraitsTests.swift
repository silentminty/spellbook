import CoreGraphics
import Foundation
import Testing
@testable import immich_native

struct LivePortraitsTests {
    @Test func baysPackFramesWithoutOverlapAtEitherHeight() {
        let assets = portraits(count: 90)
        for height: CGFloat in [300, 480] {
            let wall = LivePortraitWall.layout(assets: assets, height: height)
            let counts = Set(wall.bays.map(\.frameRange.count))
            #expect(counts == (height == 300 ? [1, 2] : [1, 2, 3]))
            #expect(wall.frames.map(\.assetID) == assets.map(\.id))
            #expect(wall.bays.flatMap { $0.frameRange } == Array(assets.indices))

            for bay in wall.bays {
                let frames = wall.frames[bay.frameRange]
                #expect(frames.filter(\.hangsFromRail).map(\.assetID) == frames.prefix(1).map(\.assetID))
                for frame in frames {
                    #expect(frame.rect.minX >= bay.minX && frame.rect.maxX <= bay.maxX)
                    #expect(frame.rect.minY > 0 && frame.rect.maxY < height)
                }
                for (upper, lower) in zip(frames, frames.dropFirst()) {
                    #expect(upper.rect.maxY < lower.rect.minY)
                    #expect(upper.rect.midX < lower.rect.midX)
                }
            }
            for (left, right) in zip(wall.bays, wall.bays.dropFirst()) {
                #expect(left.maxX < right.minX)
            }
            #expect(wall.width > (wall.bays.last?.maxX ?? 0))
        }
    }

    @Test func layoutVariesByBayButIsRepeatableAndKeepsPhotoShapes() {
        let assets = portraits(count: 90)
        let wall = LivePortraitWall.layout(assets: assets, height: 300)
        #expect(wall == LivePortraitWall.layout(assets: assets, height: 300))
        // The fixture geometry also checks stability across separate test runs.
        #expect(wall.bays.first?.frameRange == 0..<2)
        #expect(
            wall.frames.prefix(2).map(\.rect.size) == [CGSize(width: 31, height: 79), CGSize(width: 43, height: 57)])
        let singleFrames = wall.bays.filter { $0.frameRange.count == 1 }.map { wall.frames[$0.frameRange.lowerBound] }
        #expect(Set(singleFrames.map(\.rect.minY)).count > 1)
        #expect(Set(singleFrames.map { $0.rect.width * $0.rect.height }).count > 1)

        for (asset, frame) in zip(assets, wall.frames) {
            #expect(abs(frame.rect.width / frame.rect.height - asset.ratio) < 0.12)
        }
        // Changing the shape of a photo in an otherwise identical bay keeps its area.
        var alternate = assets[0]
        alternate.ratio = 2.5
        let original = LivePortraitWall.layout(assets: [assets[0]], height: 300).frames[0].rect
        let wide = LivePortraitWall.layout(assets: [alternate], height: 300).frames[0].rect
        let originalArea = original.width * original.height
        #expect(abs(wide.width * wide.height - originalArea) / originalArea < 0.03)
    }

    @Test func plaquesStartEveryLocalYearAndBreakBays() throws {
        let newYear = LocalClock.date(year: 2025)
        let assets = [
            portrait("new", date: newYear.addingTimeInterval(5400)),
            portrait("local-last-year", date: newYear.addingTimeInterval(3600), offset: -2),
            portrait("also-last-year", date: newYear.addingTimeInterval(-3600)),
            portrait("older", date: LocalClock.date(year: 2022)),
        ]
        let wall = LivePortraitWall.layout(assets: assets, height: 480)
        #expect(wall.plaques.map(\.year) == [2025, 2024, 2022])
        #expect(wall.plaques.map(\.firstAssetID) == ["new", "local-last-year", "older"])

        for plaque in wall.plaques {
            let bay = try #require(
                wall.bays.first { wall.frames[$0.frameRange.lowerBound].assetID == plaque.firstAssetID })
            #expect(plaque.x > 0 && plaque.x < bay.minX)
            if let previousBay = wall.bays.last(where: { $0.maxX < bay.minX }) {
                #expect(plaque.x > previousBay.maxX)
            }
        }
    }

    @Test func frontFramePicksNearestCenterAndOffsetsCanCenterEveryFrame() throws {
        let wall = LivePortraitWall.layout(assets: portraits(count: 12), height: 300)
        let first = try #require(wall.frames.first)
        let last = try #require(wall.frames.last)
        let midpoint = (first.rect.midX + wall.frames[1].rect.midX) / 2
        #expect(wall.frontFrame(at: -100) == first)
        #expect(wall.frontFrame(at: midpoint) == first)
        #expect(wall.frontFrame(at: midpoint + 1) == wall.frames[1])
        #expect(wall.frontFrame(at: wall.width + 100) == last)

        for viewportWidth: CGFloat in [320, 1024, wall.width + 40] {
            let insets = wall.centeringInsets(viewportWidth: viewportWidth)
            let maxOffset = wall.width + insets.leading + insets.trailing - viewportWidth
            for frame in wall.frames {
                let offset = try #require(wall.scrollOffset(for: frame.assetID, viewportWidth: viewportWidth))
                #expect(offset >= 0 && offset <= maxOffset + 0.0001)
                let wallCenter = offset + viewportWidth / 2 - insets.leading
                #expect(abs(wallCenter - frame.rect.midX) < 0.0001)
                #expect(wall.frontFrame(at: wallCenter) == frame)
            }
        }
        #expect(wall.scrollOffset(for: "unknown", viewportWidth: 320) == nil)
    }

    @Test func neighborsFollowWallOrderAndStopAtTheEnds() throws {
        let wall = LivePortraitWall.layout(assets: portraits(count: 8), height: 300)
        for index in wall.frames.indices {
            let neighbors = try #require(wall.neighbors(of: wall.frames[index].assetID))
            #expect(neighbors.previous == (index > 0 ? wall.frames[index - 1] : nil))
            #expect(neighbors.next == (index + 1 < wall.frames.count ? wall.frames[index + 1] : nil))
        }
        #expect(wall.neighbors(of: "unknown") == nil)

        let empty = LivePortraitWall.layout(assets: [], height: 300)
        #expect(empty.width == 0 && empty.bays.isEmpty && empty.plaques.isEmpty)
        #expect(empty.frontFrame(at: 0) == nil && empty.neighbors(of: "unknown") == nil)
    }

    @Test func wallKeepsStillAndLivePhotosInOrderAndSkipsTrash() {
        var assets = portraits(count: 5_000)
        assets.insert(portrait("trashed", trashed: true), at: 10)
        assets.insert(portrait("still", live: false), at: 10)
        let wall = LivePortraitWall.layout(assets: assets, height: 480)
        #expect(wall.frames.map(\.assetID) == assets.filter { !$0.isTrashed }.map(\.id))
    }

    @Test func livePortraitSelectionKeepsTheSameHang() {
        let live = Array(portraits(count: 90).reversed())
        let library = live + [portrait("trashed", trashed: true), portrait("still", live: false)]
        let selected = Array(LivePortraits.assets(in: .all, from: library).reversed())
        for height: CGFloat in [300, 480] {
            let original = LivePortraitWall.layout(assets: live, height: height)
            #expect(original.frames.map(\.assetID) == live.map(\.id))
            #expect(LivePortraitWall.layout(assets: selected, height: height) == original)
        }
    }

    @Test func renderWindowKeepsIntersectingBaysAndSkipsPlaqueGaps() throws {
        let wall = LivePortraitWall.layout(assets: portraits(count: 5_000), height: 480)
        let middle = wall.bays.count / 2
        let first = wall.bays[middle]
        let last = wall.bays[middle + 2]
        #expect(
            wall.visibleFrameIndices(minX: first.maxX, maxX: last.minX)
                == first.frameRange.lowerBound..<last.frameRange.upperBound)
        let plaque = try #require(wall.plaques.first)
        #expect(wall.visibleFrameIndices(minX: 0, maxX: plaque.x).isEmpty)
        #expect(wall.visibleFrameIndices(minX: wall.width, maxX: wall.width + 300).isEmpty)

        let empty = LivePortraitWall.layout(assets: [], height: 480)
        #expect(empty.visibleFrameIndices(minX: 0, maxX: 350).isEmpty)
    }

    @Test func adjacentPlaquesFollowWallOrderAcrossMissingYears() {
        let assets = [2025, 2021, 2019].map { portrait(String($0), date: LocalClock.date(year: $0)) }
        let wall = LivePortraitWall.layout(assets: assets, height: 480)
        #expect(wall.adjacentPlaque(at: 0, forward: true)?.year == 2021)
        #expect(wall.adjacentPlaque(at: 0, forward: false) == nil)
        #expect(wall.adjacentPlaque(at: wall.plaques[1].x, forward: true)?.year == 2019)
        #expect(wall.adjacentPlaque(at: wall.plaques[1].x, forward: false)?.year == 2025)
        #expect(wall.adjacentPlaque(at: wall.width, forward: true) == nil)
    }

    @Test func subtitlesCountPortraitsAndNameThePerson() {
        #expect(LivePortraits.subtitle(count: 86) == "86 portraits · oldest to newest")
        #expect(LivePortraits.subtitle(count: 1) == "1 portrait · oldest to newest")
        #expect(LivePortraits.subtitle(count: 214, personName: "Maya") == "Maya · 214 portraits")
        #expect(LivePortraits.subtitle(count: 0, personName: "") == "0 portraits · oldest to newest")
    }

    @Test func stepCloserRectFitsThePageAndKeepsTheShape() {
        let phone = CGSize(width: 402, height: 780)
        for ratio in [0.4, 0.75, 1, 1.5, 2.5] {
            let rect = LivePortraits.stepCloserRect(ratio: ratio, page: phone)
            #expect(rect.minX >= 28 - 0.001 && rect.maxX <= phone.width - 28 + 0.001)
            #expect(rect.minY >= 24 && rect.height <= phone.height * 0.58 + 0.001)
            #expect(abs(rect.midX - phone.width / 2) < 0.001)
            #expect(abs(rect.width / rect.height - ratio) < 0.001)
        }
        let tall = LivePortraits.stepCloserRect(ratio: 0.4, page: phone)
        #expect(abs(tall.height - phone.height * 0.58) < 0.001)
        let wide = LivePortraits.stepCloserRect(ratio: 2.5, page: phone)
        #expect(abs(wide.width - (phone.width - 56)) < 0.001)
        #expect(LivePortraits.stepCloserRect(ratio: .nan, page: phone).width == phone.width - 56)
    }

    @Test func zoomScalesTheHangAndCentersASmallerWall() throws {
        let wall = LivePortraitWall.layout(assets: portraits(count: 40), height: 500)
        let small = wall.zoomed(0.5, height: 500)
        #expect(small.scale == 0.5 && small.offsetY == 125)
        #expect(abs(small.width - wall.width * 0.5) < 0.001)
        for (a, b) in zip(wall.frames, small.frames) {
            #expect(a.assetID == b.assetID && a.hangsFromRail == b.hangsFromRail)
            #expect(
                abs(b.rect.minX - a.rect.minX * 0.5) < 0.001 && abs(b.rect.minY - (a.rect.minY * 0.5 + 125)) < 0.001)
            #expect(abs(b.rect.width - a.rect.width * 0.5) < 0.001)
        }
        #expect(small.plaques.map(\.year) == wall.plaques.map(\.year))
        #expect(wall.zoomed(2, height: 500).offsetY == 0)
        let id = try #require(wall.frames.last?.assetID)
        #expect(small.scrollOffset(for: id, viewportWidth: 402) != nil)
        #expect(wall.zoomed(1, height: 500) == wall)
    }

    @Test func zoomInGoesUntilATypicalFrameAlmostFillsTheWall() {
        let wall = LivePortraitWall.layout(assets: portraits(count: 40), height: 500)
        let heights = wall.frames.map(\.rect.height).sorted()
        let median = heights[heights.count / 2]
        let max = wall.maxZoom(height: 500)
        #expect(max >= 1.5 && max <= 6)
        if max < 6 { #expect(abs(median * max - 450) < 0.5) }
        let levels = LivePortraitWall.zoomLevels(max: max)
        #expect(levels.first == 0.5 && levels.last == max && levels.contains(1))
        #expect(zip(levels, levels.dropFirst()).allSatisfy { $0 < $1 })
        #expect(LivePortraitWall.nextZoom(from: 1, max: max, zoomingIn: false) == 0.75)
        #expect(LivePortraitWall.nextZoom(from: 0.5, max: max, zoomingIn: false) == nil)
        #expect(LivePortraitWall.nextZoom(from: max, max: max, zoomingIn: true) == nil)
        #expect(LivePortraitWall.zoomLevels(max: 4).last == 4)
    }

    @Test func zoomKeepsTheMiddleOfTheWallStill() {
        let wall = LivePortraitWall.layout(assets: portraits(count: 60), height: 500)
        let viewport: CGFloat = 402
        let offset: CGFloat = 900
        let anchor: CGFloat = 201
        let leading = { (z: CGFloat) in wall.zoomed(z, height: 500).centeringInsets(viewportWidth: viewport).leading }
        let point = offset + anchor - leading(1)
        for z in [0.5, 0.8, 1.5, 3] as [CGFloat] {
            let x = wall.zoomScrollOffset(from: 1, offset: offset, to: z, anchorX: anchor, viewportWidth: viewport)
            #expect(abs((x + anchor - leading(z)) / z - point) < 0.001)
        }
        // Up and down: zoomed in around the middle, then back out to no vertical scroll.
        #expect(LivePortraitWall.zoomScrollOffsetY(height: 500, from: 1, offset: 0, to: 2, anchorY: 250) == 250)
        #expect(LivePortraitWall.zoomScrollOffsetY(height: 500, from: 2, offset: 250, to: 1, anchorY: 250) == 0)
        #expect(LivePortraitWall.zoomScrollOffsetY(height: 500, from: 1, offset: 0, to: 0.5, anchorY: 250) == 0)
        #expect(LivePortraitWall.zoomScrollOffsetY(height: 500, from: 3, offset: 1000, to: 2, anchorY: 250) <= 500)
    }

    @Test func scrubMapGivesEveryMonthATickAndMapsBothWays() throws {
        let assets = [
            portrait("a", date: LocalClock.date(year: 2023, month: 12, day: 25)),
            portrait("trashed", date: LocalClock.date(year: 2024, month: 12), trashed: true),
            portrait("b", date: LocalClock.date(year: 2025, month: 1, day: 5)),
            portrait("c", date: LocalClock.date(year: 2025, month: 1, day: 9)),
            portrait("d", date: LocalClock.date(year: 2025, month: 3, day: 2)),
            portrait("e", date: LocalClock.date(year: 2025, month: 3, day: 9)),
        ]
        let wall = LivePortraitWall.layout(assets: assets, height: 500)
        let map = LivePortraitScrubMap(wall: wall, assets: assets)
        #expect(map.runs.map(\.month) == [202312, 202501, 202503])
        #expect(map.runs.map(\.startsYear) == [true, true, false])
        let slot = LivePortraitScrubMap.slot
        #expect(
            map.runs.map(\.rulerX) == [0, slot + LivePortraitScrubMap.yearGap, 2 * slot + LivePortraitScrubMap.yearGap])
        #expect(map.endRulerX == map.runs[2].rulerX + slot)
        // A month's first portrait sits at its tick, and the mapping runs both ways in between.
        let b = try #require(wall.frames.first { $0.assetID == "b" })
        #expect(map.rulerX(atWallX: b.rect.midX) == map.runs[1].rulerX)
        #expect(map.wallX(atRulerX: map.runs[1].rulerX) == b.rect.midX)
        let between = (map.runs[1].rulerX + map.runs[2].rulerX) / 2
        #expect(abs(map.rulerX(atWallX: map.wallX(atRulerX: between)) - between) < 0.001)
        #expect(map.rulerX(atWallX: -100) == 0 && map.rulerX(atWallX: 1e6) == map.endRulerX)
        #expect(map.runIndex(atRulerX: between) == 1)
        #expect(LivePortraitScrubMap(wall: LivePortraitWall.layout(assets: [], height: 500), assets: []).runs.isEmpty)
    }

    @Test func scrubMapFollowsCustomWallPositionsInBothDirections() {
        let map = LivePortraitScrubMap(monthStarts: [(202412, 80), (202501, 180), (202502, 380)], endWallX: 500)
        #expect(map.runs.map(\.rulerX) == [0, 26, 40])
        #expect(map.wallX(atRulerX: 26) == 180)
        #expect(map.rulerX(atWallX: 180) == 26)
        #expect(map.wallX(atRulerX: 33) == 280)
        #expect(map.rulerX(atWallX: 280) == 33)
        #expect(map.wallX(atRulerX: 47) == 440)
        #expect(map.rulerX(atWallX: 440) == 47)
        #expect(map.wallX(atRulerX: 100) == 500)
        #expect(map.rulerX(atWallX: 600) == map.endRulerX)
    }

    @Test func plateFollowsTiltFromTheFirstReadingAndClamps() {
        var tilt = LenticularTilt()
        #expect(tilt.update(angle: 30, at: 0) == 0)
        var value = 0.0
        for step in 1...60 { value = tilt.update(angle: 50, at: Double(step) / 60) }
        #expect(abs(value - 1) < 0.01)
        for step in 61...120 { value = tilt.update(angle: 20, at: Double(step) / 60) }
        #expect(abs(value + 0.5) < 0.01)
        for step in 121...180 { value = tilt.update(angle: -40, at: Double(step) / 60) }
        #expect(abs(value + 1) < 0.01)
        #expect(!tilt.isRocking)
    }

    @Test func plateRocksWhenStillAndResumesWithoutAJump() {
        var tilt = LenticularTilt()
        var value = 0.0
        for step in 0...170 { value = tilt.update(angle: 0.2 * sin(Double(step)), at: Double(step) / 60) }
        #expect(!tilt.isRocking && abs(value) < 0.02)
        var seen: [Double] = []
        for step in 181...600 {
            value = tilt.update(angle: 0, at: Double(step) / 60)
            seen.append(value)
        }
        #expect(tilt.isRocking)
        #expect((seen.max() ?? 0) > 0.5 && (seen.min() ?? 0) < -0.3)

        let before = value
        let after = tilt.update(angle: 5, at: 601.0 / 60)
        #expect(!tilt.isRocking)
        #expect(abs(after - before) < 0.05)
    }

    @Test func afterARestThePlateGoesOnFromWhereItStood() {
        var tilt = LenticularTilt()
        _ = tilt.update(angle: 0, at: 0)
        var value = 0.0
        for step in 1...60 { value = tilt.update(angle: 10, at: Double(step) / 60) }
        #expect(abs(value - 0.5) < 0.01)
        // The phone is held another way afterwards.
        tilt.rest()
        #expect(abs(tilt.update(angle: -30, at: 61.0 / 60) - value) < 0.001)
        #expect(tilt.update(angle: -25, at: 62.0 / 60) > value)
    }

    @Test func plateRocksByItselfWithoutASensor() {
        var tilt = LenticularTilt()
        var values: [Double] = []
        for step in 0..<(8 * 30) { values.append(tilt.idle(at: Double(step) / 30)) }
        #expect(tilt.isRocking)
        #expect(abs(values[0]) < 0.05)
        #expect((values.max() ?? 0) > 0.6 && (values.min() ?? 0) < -0.6)
    }

    @Test func plateShowsThePhotoNearLevelAndTheEndsAtFullTilt() {
        #expect(LenticularTilt.frame(for: 0, count: 20) == nil)
        #expect(LenticularTilt.frame(for: 0.05, count: 20) == nil)
        #expect(LenticularTilt.frame(for: -1, count: 20) == 0)
        #expect(LenticularTilt.frame(for: 1, count: 20) == 19)
        #expect(LenticularTilt.frame(for: 3, count: 20) == 19)
        #expect(LenticularTilt.frame(for: 0.5, count: 20) == 14)
        #expect(LenticularTilt.frame(for: 1, count: 0) == nil)
        #expect(LenticularTilt.frame(for: .nan, count: 20) == nil)
    }

    @Test func labelsUseLocalDateAndAnOptionalCity() {
        let utc = LocalClock.date(year: 2024, month: 7, day: 15)
        let locale = Locale(identifier: "en_US_POSIX")
        var asset = portrait("city", date: utc, offset: -1, city: "Algarve")
        #expect(LivePortraits.label(for: asset, locale: locale) == "Algarve · Jul 2024")
        #expect(LivePortraits.fullLabel(for: asset, locale: locale) == "Sunday, July 14, 2024 · Algarve")

        asset.city = nil
        #expect(LivePortraits.label(for: asset, locale: locale) == "Jul 2024")
        #expect(LivePortraits.fullLabel(for: asset, locale: locale) == "Sunday, July 14, 2024")
        #expect(LivePortraits.label(for: asset, locale: Locale(identifier: "fr_FR")) == "juil. 2024")

        asset.city = "  "
        #expect(LivePortraits.label(for: asset, locale: locale) == "Jul 2024")
        let boundary = portrait("boundary", date: LocalClock.date(year: 2025), offset: -1)
        #expect(LivePortraits.label(for: boundary, locale: locale) == "Dec 2024")
    }

    @Test func roomsFilterAndSortTheirPortraits() {
        let day = LocalClock.date(year: 2025)
        let older = portrait("older", favorite: true)
        let newer = portrait("newer", date: day)
        let tied = portrait("a", date: day, favorite: true)
        let trashed = portrait("gone", date: day, favorite: true, trashed: true)
        let still = portrait("still", date: day, live: false, favorite: true)
        var video = portrait("video", date: day, favorite: true)
        video.isImage = false
        let library = [older, newer, trashed, video, still, tied]
        #expect(LivePortraits.assets(in: .all, from: library) == [tied, newer, older])
        #expect(LivePortraits.assets(in: .favorites, from: library) == [tied, older])
        #expect(LivePortraits.hasFavorites(in: library))
        #expect(!LivePortraits.hasFavorites(in: [newer, trashed, still, video]))
        #expect(LivePortraits.assets(in: .favorites, from: [newer, trashed, still, video]).isEmpty)
        #expect(
            LivePortraits.assets(in: .person(id: "maya", assets: [older, trashed, newer, still]), from: library) == [
                newer, older,
            ])
        #expect(LivePortraits.assets(in: .person(id: "maya", assets: [trashed, still]), from: library).isEmpty)
    }

    @Test func todaysPortraitRotatesThroughFavoritesIncludingOlderOnes() {
        let reference = LocalClock.date(year: 2020)
        let oldFavorite = portrait("old-favorite", date: .distantPast, favorite: true)
        let newFavorite = portrait("new-favorite", date: LocalClock.date(year: 2026), favorite: true)
        let library =
            portraits(count: 40) + [oldFavorite, newFavorite, portrait("gone", favorite: true, trashed: true)]
        #expect(LivePortraits.todaysPortrait(liveAssets: library, today: reference) == newFavorite)
        #expect(
            LivePortraits.todaysPortrait(liveAssets: library, today: reference.addingTimeInterval(86_399))
                == newFavorite)
        #expect(
            LivePortraits.todaysPortrait(liveAssets: library, today: reference.addingTimeInterval(86_400))
                == oldFavorite)
        #expect(
            LivePortraits.todaysPortrait(liveAssets: library, today: reference.addingTimeInterval(-86_400))
                == oldFavorite)
    }

    @Test func todaysPortraitCountsHeartsGivenAndTakenInTheApp() {
        let reference = LocalClock.date(year: 2020)
        let favorite = portrait("favorite", date: .distantPast, favorite: true)
        let library = portraits(count: 5) + [favorite]
        #expect(LivePortraits.todaysPortrait(liveAssets: library, today: reference) == favorite)
        let given = LivePortraits.todaysPortrait(
            liveAssets: library, favorites: [library[3].id: true, "favorite": false], today: reference)
        #expect(given?.id == library[3].id && given?.isFavorite == true)
        let taken = LivePortraits.todaysPortrait(liveAssets: library, favorites: ["favorite": false], today: reference)
        #expect(taken == library[0])
    }

    @Test func todaysPortraitFallsBackToNewestThirtyAndHandlesAnEmptyRoom() {
        let reference = LocalClock.date(year: 2020)
        let assets = portraits(count: 35)
        let gone = portrait("gone", favorite: true, trashed: true)
        let still = portrait("still", live: false, favorite: true)
        let library = assets.reversed() + [gone, still]
        #expect(LivePortraits.todaysPortrait(liveAssets: library, today: reference) == assets[0])
        #expect(
            LivePortraits.todaysPortrait(liveAssets: library, today: reference.addingTimeInterval(29 * 86_400))
                == assets[29])
        #expect(
            LivePortraits.todaysPortrait(liveAssets: library, today: reference.addingTimeInterval(30 * 86_400))
                == assets[0])
        #expect(LivePortraits.todaysPortrait(liveAssets: [gone, still], today: reference) == nil)
        #expect(LivePortraits.todaysPortrait(liveAssets: [], today: reference) == nil)
    }

    @Test func viewerLivePlaybackDefaultsToOnAndPersistsBothChoices() throws {
        let suite = "LivePlaybackPreferenceTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let preference = LivePlaybackPreference(defaults: defaults)
        #expect(preference.isEnabled)
        preference.isEnabled = false
        #expect(defaults.object(forKey: "viewer.livePlayback") as? Bool == false)
        let reopened = LivePlaybackPreference(defaults: try #require(UserDefaults(suiteName: suite)))
        #expect(!reopened.isEnabled)
        reopened.isEnabled = true
        #expect(defaults.object(forKey: "viewer.livePlayback") as? Bool == true)
        #expect(preference.isEnabled)
    }

    @Test func liveAutoPlayNeedsTheSettingNoReduceMotionAndALivePhoto() {
        #expect(LivePlaybackPreference.shouldAutoPlay(enabled: true, reduceMotion: false, isLivePhoto: true))
        #expect(!LivePlaybackPreference.shouldAutoPlay(enabled: false, reduceMotion: false, isLivePhoto: true))
        #expect(!LivePlaybackPreference.shouldAutoPlay(enabled: true, reduceMotion: true, isLivePhoto: true))
        #expect(!LivePlaybackPreference.shouldAutoPlay(enabled: true, reduceMotion: false, isLivePhoto: false))
    }

    private func portraits(count: Int) -> [Asset] {
        let date = LocalClock.date(year: 2024, month: 7, day: 14)
        let ratios = [0.4, 0.75, 1, 1.5, 2.5]
        return (0..<count).map { index in
            portrait(
                "portrait-\(index)", date: date.addingTimeInterval(-Double(index)), ratio: ratios[index % ratios.count])
        }
    }

    private func portrait(
        _ id: String,
        date: Date = LocalClock.date(year: 2024),
        offset: Double = 0,
        ratio: Double = 1,
        live: Bool = true,
        favorite: Bool = false,
        trashed: Bool = false,
        city: String? = nil
    ) -> Asset {
        Asset(
            id: id, fileCreatedAt: date, localOffsetHours: offset, isImage: true, ratio: ratio,
            livePhotoVideoId: live ? "motion-\(id)" : nil, isFavorite: favorite, isTrashed: trashed, city: city)
    }
}
