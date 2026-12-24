import Foundation
import Testing
@testable import immich_native

nonisolated struct WideWorldTileTests {
    private func photo(city: String? = nil, country: String? = nil) -> Asset {
        var asset = Asset(id: "a", fileCreatedAt: LocalClock.date(year: 2019, month: 10, day: 5), localOffsetHours: 0,
                          isImage: true, ratio: 4, isFavorite: false, isTrashed: false, projectionType: nil)
        asset.city = city
        asset.country = country
        return asset
    }

    @Test func titleHasPlaceAndYearOrElseTheMonth() {
        #expect(WideWorldTile.line(for: photo(city: "Grand Canyon", country: "United States")) == "Grand Canyon, 2019")
        #expect(WideWorldTile.line(for: photo(country: "Iceland")) == "Iceland, 2019")
        #expect(WideWorldTile.line(for: photo()) == LocalClock.string(photo().localDate, .monthLongYear))
    }

    @Test func voiceOverSaysTodaysSpellWhenLarge() {
        #expect(WideWorldTile.label(line: "Grand Canyon, 2019", size: .wide) == "Wide world: Grand Canyon, 2019")
        #expect(WideWorldTile.label(line: "Grand Canyon, 2019", size: .large) == "Today's spell, Wide world: Grand Canyon, 2019")
        #expect(WideWorldTile.label(line: nil, size: .small) == "Wide world")
    }

    private func motion(_ size: SpellTileSize, width: Double, height: Double, ratio: Double = 4,
                        sphere: Bool = false) -> WideWorldTile.Motion {
        WideWorldTile.Motion(size: size, width: width, height: height, ratio: ratio, isSphere: sphere)
    }

    @Test func photoHasItsDesignHeightAndSpeed() {
        let large = motion(.large, width: 350, height: 204)
        #expect(large.photoHeight == 300 && large.photoWidth == 1200 && large.speed == 16 && !large.wraps)
        let wide = motion(.wide, width: 350, height: 104)
        #expect(wide.photoHeight == 210 && wide.speed == 11)
        let small = motion(.small, width: 169, height: 160)
        #expect(small.photoHeight == 230 && small.speed == 12)
        // A stretched iPad tile grows the photo with it.
        #expect(motion(.small, width: 169, height: 320).photoHeight == 460)
    }

    @Test func aNarrowPhotoStillFillsTheTile() {
        let narrow = motion(.large, width: 900, height: 204, ratio: 2.3)
        #expect(narrow.photoWidth == 900 && narrow.travel == 0)
        #expect(narrow.offset(at: 100) == 0)
    }

    @Test func aPanoramaStartsInTheMiddleAndTurnsBack() {
        let motion = motion(.large, width: 350, height: 204)
        #expect(motion.travel == 850 && motion.duration == 850.0 / 16 && motion.cycle == 2 * motion.duration)
        #expect(motion.offset(at: motion.start) == motion.middle)
        #expect(motion.offset(at: 0) == 0)
        #expect(motion.offset(at: motion.duration) == -850)
        #expect(motion.offset(at: motion.duration + 1) == -834)
        #expect(motion.offset(at: motion.cycle + 1) == -16)
    }

    @Test func aSphereGoesAroundWithoutASeam() {
        let motion = motion(.large, width: 350, height: 204, ratio: 2, sphere: true)
        #expect(motion.wraps)
        #expect(abs(motion.photoHeight - 300 / 0.41) < 0.001)
        #expect(abs(motion.photoWidth - 600 / 0.41) < 0.001)
        #expect(motion.travel == motion.photoWidth && motion.cycle == motion.duration)
        #expect(abs(motion.offset(at: motion.start) - motion.middle) < 0.001)
        #expect(abs(motion.offset(at: motion.cycle + 1) + 16) < 0.001)
    }

    @Test func aCroppedSphereTurnsBack() {
        let cropped = motion(.large, width: 350, height: 204, ratio: 4, sphere: true)
        #expect(!cropped.wraps && cropped.photoHeight == 300)
    }
}
