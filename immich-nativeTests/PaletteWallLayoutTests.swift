import CoreGraphics
import Foundation
import Testing
@testable import immich_native

struct PaletteWallLayoutTests {
    private let today = LocalClock.date(year: 2026, month: 7, day: 20)
    private let height = PaletteWallLayout.referenceHeight

    @Test(arguments: 1...5)
    func hangsASmallMonthWholeInIncreasingFrameCenters(count: Int) throws {
        let page = makePage(assets(month: 7, count: count))
        let layout = PaletteWallLayout(page: page, height: height)
        let section = layout.sections[6]
        let painted = try #require(section.painted)
        let frames = layout.wall.frames
        #expect(frames.count == count)
        #expect(frames.map(\.assetID) == PaletteWallPicks.photos(for: painted).map(\.id))
        #expect(section.more == nil)
        #expect(zip(frames, frames.dropFirst()).allSatisfy { $0.0.rect.midX < $0.1.rect.midX })
        #expect(frames.enumerated().allSatisfy { $0.element.hangsFromRail == ($0.offset != 2 && $0.offset != 4) })
        #expect(section.bay.frameRange == 0..<count)
        #expect(frames.allSatisfy { $0.rect.minX > section.bay.minX && $0.rect.maxX < section.bay.maxX })
        #expect(section.width == (count == 5 ? 634 : [330, 472, 492, 614][count - 1]))

        let first = try #require(frames.first)
        #expect(first.rect.offsetBy(dx: -section.bay.minX, dy: 0) == CGRect(x: 42, y: 48, width: 216, height: 278))
        #expect(layout.photos.first?.label.hasPrefix("Lisbon · ") == true)
        #expect(layout.photos.dropFirst().allSatisfy { !$0.label.contains("Lisbon") })
    }

    @Test func wallScalesWithHeightAndCanRenderAcrossEmptyBays() {
        let page = makePage(assets(month: 1, count: 2) + assets(month: 7, count: 5))
        let full = PaletteWallLayout(page: page, height: height)
        let half = PaletteWallLayout(page: page, height: height / 2)
        #expect(half.wall.width == full.wall.width / 2)
        #expect(half.wall.frames.map(\.rect) == full.wall.frames.map { $0.rect.applying(.init(scaleX: 0.5, y: 0.5)) })
        #expect(half.paintStops == full.paintStops)
        #expect(
            full.wall.visibleFrameIndices(minX: full.sections[1].bay.minX + 1, maxX: full.sections[5].bay.maxX - 1)
                .isEmpty)
        #expect(full.wall.visibleFrameIndices(minX: 0, maxX: full.wall.width) == 0..<7)
    }

    @Test func currentYearEndsAfterItsCurrentMonthAndEarlierYearsHangAllTwelve() {
        let current = PaletteWallLayout(
            page: makePage(assets(month: 4, count: 1) + assets(month: 8, count: 1)), height: height)
        #expect(current.sections.map(\.id) == Array(0..<7))
        #expect(current.sections.last?.bay.maxX == current.wall.width)
        #expect(current.sections[6].painted == nil)
        #expect(current.photos.map(\.month) == [3])
        #expect(current.wall.plaques.isEmpty)

        let earlier = PaletteWallLayout(
            page: makePage(assets(month: 4, count: 1, year: 2025), year: 2025), height: height)
        #expect(earlier.sections.map(\.id) == Array(0..<12))
        #expect(earlier.sections[11].painted == nil)
        #expect(earlier.sections[11].width == 330)
        #expect(earlier.photos.map(\.month) == [3])
    }

    @Test func paintHoldsItsThreeColorsExceptAtTheSeventyPointEdges() throws {
        let page = makePage(assets(month: 2, count: 5))
        let layout = PaletteWallLayout(page: page, height: height)
        let first = layout.sections[0]
        let second = layout.sections[1]
        let third = layout.sections[2]
        let painted = try #require(second.painted)
        let width = layout.wall.width
        #expect(
            Array(layout.paintStops.prefix(5)) == [
                .init(location: 0, colors: PaletteWallLayout.plaster),
                .init(location: (first.bay.maxX - 70) / width, colors: PaletteWallLayout.plaster),
                .init(location: (second.bay.minX + 70) / width, colors: painted.standout.colors),
                .init(location: (second.bay.maxX - 70) / width, colors: painted.standout.colors),
                .init(location: (third.bay.minX + 70) / width, colors: PaletteWallLayout.plaster),
            ])
        #expect(layout.paintStops.last?.location == 1)
    }

    @Test func centerFindsTheMonthEvenWhenThereIsNoFrameToSpotlight() throws {
        let layout = PaletteWallLayout(
            page: makePage(assets(month: 1, count: 1) + assets(month: 3, count: 5)), height: height)
        let february = layout.sections[1].bay
        #expect(layout.month(at: february.minX - 1) == 0)
        #expect(layout.month(at: february.minX) == 1)
        #expect(layout.month(at: february.maxX) == 2)
        #expect(layout.month(at: layout.wall.width) == 6)
        #expect(layout.spotlightFrame(at: try #require(layout.target(for: 0))) == 0)
        #expect(layout.spotlightFrame(at: try #require(layout.target(for: 1))) == nil)
        #expect(layout.spotlightFrame(at: february.maxX) == 1)
        #expect(layout.target(for: 7) == nil)
    }

    @Test func switchingBetweenFanAndWallRoundTripsPaintedAndBareMonths() throws {
        let page = makePage(assets(month: 3, count: 1))
        let layout = PaletteWallLayout(page: page, height: height)
        for fanChip in [2, 4] {
            let month = try #require(layout.entryMonth(fromFan: fanChip, today: today))
            let x = try #require(layout.target(for: month))
            #expect(layout.month(at: x) == fanChip)
        }
        #expect(layout.entryMonth(fromFan: PalettePageLayout.labelIndex, today: today) == 6)

        let past = PaletteWallLayout(page: makePage(assets(month: 3, count: 1, year: 2025), year: 2025), height: height)
        #expect(past.entryMonth(fromFan: PalettePageLayout.labelIndex, today: today) == 2)
        #expect(past.entryMonth(fromFan: 11, today: today) == 11)
    }

    @Test func rehangingKeepsTheSamePlaceWhenASectionChangesWidthOrBecomesBare() throws {
        let original = PaletteWallLayout(
            page: makePage(assets(month: 1, count: 3) + assets(month: 6, count: 5)), height: height)
        let rebuilt = PaletteWallLayout(page: makePage(assets(month: 1, count: 1)), height: height)
        let before = original.sections[5].bay
        let after = rebuilt.sections[5].bay
        let center = before.minX + (before.maxX - before.minX) * 0.75
        let newCenter = try #require(rebuilt.position(matching: center, in: original))
        #expect(rebuilt.month(at: newCenter) == 5)
        #expect(newCenter == after.minX + (after.maxX - after.minX) * 0.75)
        #expect(original.position(matching: center, in: original) == center)
        #expect(rebuilt.spotlightFrame(at: newCenter) == nil)
    }

    @Test func anEntirelyBareWallCanCenterAndZoomItsLastMonth() throws {
        let layout = PaletteWallLayout(page: makePage([]), height: height)
        let width: CGFloat = 390
        let target = try #require(layout.target(for: 6))
        let zoom: CGFloat = 0.5
        let wall = layout.wall
        let inset = wall.centeringInsets(viewportWidth: width)
        let offset = target + inset.leading - width / 2
        let scrolled = wall.zoomScrollOffset(
            from: 1, offset: offset, to: zoom, anchorX: width / 2, viewportWidth: width)
        #expect(wall.frames.isEmpty)
        #expect(inset.leading == width / 2 - 165 && inset.trailing == width / 2 - 165)
        #expect(
            scrolled == target * zoom + wall.zoomed(zoom, height: height).centeringInsets(viewportWidth: width).leading
                - width / 2)
    }

    @Test func theRoomStopsAtItsEndsButStillCentersTheOuterPhotos() throws {
        let layout = PaletteWallLayout(
            page: makePage(assets(month: 1, count: 5) + assets(month: 7, count: 5)), height: height)
        let width: CGFloat = 390
        let inset = layout.wall.centeringInsets(viewportWidth: width)
        let last = try #require(layout.wall.frames.last)
        #expect(inset.leading == width / 2 - 150)
        #expect(inset.trailing == width / 2 - (layout.wall.width - last.rect.midX))
    }

    @Test(arguments: [(3, 3), (5, 5), (49, 5), (50, 6), (240, 9), (688, 15), (5_000, 15)])
    func biggerMonthsHangMorePhotos(photos: Int, hung: Int) {
        #expect(PaletteWallPicks.count(for: photos) == hung)
    }

    @Test(arguments: 6...15)
    func bigMonthsKeepTheirPhotosApartAndLeaveRoomForNameAndPlaque(count: Int) throws {
        let hang = PaletteWallLayout.hang(count: count)
        let rects = hang.spots.map(\.rect)
        #expect(rects.count == count)
        #expect(zip(rects, rects.dropFirst()).allSatisfy { $0.0.midX < $0.1.midX })
        for (index, rect) in rects.enumerated() {
            #expect(rects.dropFirst(index + 1).allSatisfy { !$0.intersects(rect.insetBy(dx: -5, dy: -5)) })
            // Labels stay clear of the baseboard; the name's end and the plaque's column stay open underneath.
            #expect(rect.maxY < 450)
            if rect.minX < 500 || rect.maxX > hang.lastColumnX - 60 {
                #expect(rect.maxY < 345 || rect.maxX <= hang.lastColumnX - 60)
            }
        }
        let last = try #require(rects.last)
        #expect(last.maxX < hang.width)
    }

    @Test func aBigMonthHangsFavoritesThenDifferentDaysAndCountsTheRest() throws {
        let photos = (0..<300).map { index in
            let date = LocalClock.date(year: 2026, month: 6, day: index % 30 + 1).addingTimeInterval(Double(index))
            return Asset(
                id: "p\(index)", fileCreatedAt: date, localOffsetHours: 0, isImage: index % 7 != 0, ratio: 1,
                isFavorite: [31, 95, 200].contains(index), isTrashed: false, city: "Lisbon")
        }
        let layout = PaletteWallLayout(page: makePage(photos), height: height)
        let section = layout.sections[5]
        let hung = layout.photos.map(\.asset)
        #expect(hung.count == 11)
        #expect(section.more?.count == 289)
        #expect(Set(hung.map(\.id)).isSuperset(of: ["p31", "p95", "p200"]))
        #expect(hung.allSatisfy { $0.isImage })
        #expect(Set(hung.dropFirst().map { LocalClock.dayKey($0.localDate) }).count == 10)
        #expect(zip(hung.dropFirst(), hung.dropFirst(2)).allSatisfy { $0.0.localDate <= $0.1.localDate })

        // Only the columns near the screen are drawn.
        let start = section.bay.minX
        #expect(layout.wall.visibleFrameIndices(minX: start, maxX: start + 200) == 0..<1)
        #expect(layout.wall.visibleFrameIndices(minX: start, maxX: section.bay.maxX) == 0..<11)
    }

    @Test func aRefreshThatChangesNothingGivesAnEqualPage() {
        let photos = assets(month: 7, count: 5)
        #expect(makePage(photos) == makePage(photos))
        #expect(makePage(photos) != makePage(Array(photos.dropLast())))
    }

    private func makePage(_ assets: [Asset], year: Int = 2026) -> SpellPalette {
        SpellPalette.build(assets, year: year, today: today)
    }

    private func assets(month: Int, count: Int, year: Int = 2026) -> [Asset] {
        (1...count).map { day in
            let date = LocalClock.date(year: year, month: month, day: day)
            return Asset(
                id: "\(year)-\(month)-\(day)", fileCreatedAt: date, localOffsetHours: 0,
                isImage: true, ratio: 1, isFavorite: false, isTrashed: false, city: "Lisbon")
        }
    }
}
