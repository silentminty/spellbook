import Testing
import Foundation
import CoreGraphics
@testable import immich_native

struct SpellSkyTests {
    private let all = SpellID.defaultOrder
    private let widths: [CGFloat] = [350, 700]

    @Test func magnitudesFollowHeroAndOrder() {
        let order: [SpellID] = [.spin, .play, .lastTrip, .silver, .passport, .goldenHour, .yearsAgoToday]
        let sky = SpellSky.layout(visible: order, hero: .yearsAgoToday, width: 350)
        let mags = Dictionary(uniqueKeysWithValues: sky.stars.map { ($0.id, $0.magnitude) })
        #expect(mags[.yearsAgoToday] == .hero)
        for id in [SpellID.spin, .play, .lastTrip, .silver] { #expect(mags[id] == .bright) }
        for id in [SpellID.passport, .goldenHour] { #expect(mags[id] == .dim) }
        #expect(sky.stars.filter { $0.magnitude == .hero }.count == 1)
    }

    @Test func withoutAHeroTheFirstFourAreBright() {
        let sky = SpellSky.layout(visible: all, hero: nil, width: 350)
        #expect(sky.stars.filter { $0.magnitude == .bright }.map(\.id) == Array(all.prefix(4)))
        // A hero that isn't visible is ignored.
        let ignored = SpellSky.layout(visible: [.spin, .play], hero: .yearsAgoToday, width: 350)
        #expect(ignored.stars.map(\.magnitude) == [.bright, .bright])
    }

    @Test func heroIsTheTopStar() {
        for w in widths {
            let sky = SpellSky.layout(visible: all, hero: .whereItBegan, width: w)
            let hero = sky.stars.first!
            #expect(hero.id == .whereItBegan && hero.magnitude == .hero)
            #expect(hero.box.minY == SpellSky.topMargin)
            #expect(sky.stars.allSatisfy { hero.box.minY <= $0.box.minY })
        }
    }

    @Test func starsFlowDownInSavedOrder() {
        for w in widths {
            let sky = SpellSky.layout(visible: all, hero: nil, width: w)
            #expect(sky.stars.map(\.id) == all)
            for (s, t) in zip(sky.stars, sky.stars.dropFirst()) {
                #expect(t.box.minY >= s.box.minY + SpellSky.minStep - 0.001)
            }
        }
    }

    @Test func skyIsCompactOnIPhone() {
        // The mockup fits 13 stars in about 600 pt; leave some room for long names.
        #expect(SpellSky.layout(visible: all, hero: .yearsAgoToday, width: 370).height < 760)
    }

    @Test func sameInputGivesSamePositions() {
        for w in widths {
            #expect(SpellSky.layout(visible: all, hero: .spin, width: w) == SpellSky.layout(visible: all, hero: .spin, width: w))
        }
        // A spell's jitter depends on its id, not on who else is visible.
        let a = SpellSky.layout(visible: [.spin, .play], hero: nil, width: 350)
        let b = SpellSky.layout(visible: [.spin, .play, .silver], hero: nil, width: 350)
        #expect(a.stars[0].box.minY == b.stars[0].box.minY)
    }

    @Test func noOverlapsAndInsideBoundsForEverySubsetSize() {
        for w in widths {
            for count in 0...13 {
                for heroIndex in [nil, 0, count / 2, count - 1] as [Int?] {
                    let visible = Array(all.prefix(count))
                    let hero = heroIndex.flatMap { visible.indices.contains($0) ? visible[$0] : nil }
                    let sky = SpellSky.layout(visible: visible, hero: hero, width: w)
                    #expect(sky.stars.count == count)
                    #expect(Set(sky.stars.map(\.id)) == Set(visible))
                    let bounds = CGRect(x: 0, y: 0, width: w, height: sky.height)
                    for (i, s) in sky.stars.enumerated() {
                        #expect(bounds.contains(s.box), "\(s.id) outside at \(w) pt, \(count) stars")
                        #expect(s.box.contains(s.center))
                        for t in sky.stars[(i + 1)...] {
                            #expect(!s.box.intersects(t.box), "\(s.id) overlaps \(t.id) at \(w) pt, \(count) stars")
                        }
                    }
                }
            }
        }
    }

    @Test func heightGrowsWithCount() {
        for w in widths {
            let heights = (0...13).map { SpellSky.layout(visible: Array(all.prefix($0)), hero: nil, width: w).height }
            #expect(zip(heights, heights.dropFirst()).allSatisfy { $0 <= $1 })
            #expect(heights[13] > heights[1])
            #expect(heights[1] > 0)
        }
        #expect(SpellSky.layout(visible: all, hero: nil, width: 350).height > SpellSky.layout(visible: all, hero: nil, width: 700).height)
    }

    @Test func emptyInputHasNoStars() {
        let sky = SpellSky.layout(visible: [], hero: nil, width: 350)
        #expect(sky.stars.isEmpty && sky.lines.isEmpty && sky.height == 0)
        #expect(SpellSky.layout(visible: [], hero: .spin, width: 700) == .empty)
    }

    @Test func linesJoinNearNeighborsInSmallGroups() {
        let sky = SpellSky.layout(visible: all, hero: nil, width: 350)
        // 13 spells -> groups of 4, 3, 3, 3 -> at most 3 + 2 + 2 + 2 lines; long ones are left out.
        #expect(!sky.lines.isEmpty && sky.lines.count <= 9)
        let centers = Dictionary(uniqueKeysWithValues: sky.stars.map { ($0.id, $0.center) })
        for line in sky.lines {
            let a = centers[line.from]!, b = centers[line.to]!
            #expect(hypot(a.x - b.x, a.y - b.y) <= SpellSky.maxLineLength)
            #expect(line.from != line.to)
        }
        #expect(SpellSky.lines(for: [SpellID.spin]).isEmpty)
        #expect(SpellSky.lines(for: [SpellID.spin, .play]).count == 1)
        for n in 0...13 {
            #expect(SpellSky.lines(for: Array(all.prefix(n))).count <= max(0, n - 1))
        }
    }
}

@Suite("Spell subtitles and layout names")
struct SpellSubtitleTests {
    @Test func everySpellHasASubtitle() {
        let data = SpellDeckData()
        for spell in SpellID.allCases {
            #expect(!SpellSubtitle.text(for: spell, data: data, today: Date()).isEmpty, "\(spell)")
        }
        #expect(SpellSubtitle.text(for: .lastTrip, data: data, today: Date()) == "Add your first trip")
        #expect(SpellSubtitle.text(for: .spin, data: data, today: Date()) == "Land on a random day")
    }

    @Test func layoutStylesAreNamed() {
        #expect(SpellLayoutStyle.allCases.map(\.title) == ["Bento", "Sky", "Book", "Reading"])
        #expect(SpellLayoutStyle.available == [.bento, .sky, .book, .reading])
    }
}
