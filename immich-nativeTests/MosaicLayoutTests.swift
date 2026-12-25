import Testing
import UIKit
@testable import immich_native

struct MosaicGeometryTests {
    let g = MosaicGeometry(columns: 4, tile: 90, gap: 3)

    @Test func heroBlockIsThreeTileRowsThenPlainRows() {
        // 4 columns: the hero takes 3, so 1 column x 3 rows = 3 tiles sit beside it; 27 more make 7 rows of 4 (the last has 3).
        let m = MosaicMonthShape(items: 30, hero: true, leading: true)
        #expect(g.heroSide == CGFloat(3 * 90 + 2 * 3))
        #expect(g.besideItems(m) == 3)
        #expect(g.bodyHeight(m) == g.heroSide + 7 * g.pitch)
        #expect(g.sectionHeight(m, first: false) == MosaicGeometry.headerHeight(first: false) + g.bodyHeight(m) + 10)
    }

    @Test func aSmallMonthKeepsTheThreeRowHero() {
        let m = MosaicMonthShape(items: 2, hero: true, leading: true)
        #expect(g.besideItems(m) == 2)
        #expect(g.bodyHeight(m) == g.heroSide)
    }

    @Test func monthWithoutHeroIsPlainRows() {
        let m = MosaicMonthShape(items: 9, hero: false, leading: true)
        #expect(g.bodyHeight(m) == 3 * g.pitch - g.gap)
        #expect(g.itemFrame(m, item: 5) == CGRect(x: g.pitch, y: g.pitch, width: 90, height: 90))
        #expect(g.bodyHeight(MosaicMonthShape(items: 0, hero: false, leading: true)) == 0)
    }

    @Test func heroSideDecidesWhereTilesAndHeroSit() {
        let lead = MosaicMonthShape(items: 12, hero: true, leading: true)
        let trail = MosaicMonthShape(items: 12, hero: true, leading: false)
        #expect(g.heroFrame(lead) == CGRect(x: 0, y: 0, width: g.heroSide, height: g.heroSide))
        #expect(g.itemFrame(lead, item: 0).minX == 3 * g.pitch)
        #expect(g.itemFrame(lead, item: 2) == CGRect(x: 3 * g.pitch, y: 2 * g.pitch, width: 90, height: 90))
        #expect(g.heroFrame(trail).minX == g.pitch)
        #expect(g.itemFrame(trail, item: 0).minX == 0)
        // The first plain row starts under the hero block and spans every column.
        #expect(g.itemFrame(lead, item: 3) == CGRect(x: 0, y: 3 * g.pitch, width: 90, height: 90))
        #expect(g.itemFrame(lead, item: 6).minX == 3 * g.pitch)
    }

    @Test func visibleItemsMatchBruteForce() {
        for m in [
            MosaicMonthShape(items: 47, hero: true, leading: false),
            MosaicMonthShape(items: 47, hero: false, leading: true),
            MosaicMonthShape(items: 3, hero: true, leading: true),
            MosaicMonthShape(items: 0, hero: true, leading: true),
        ] {
            for band in stride(from: -200 as CGFloat, to: 1500, by: 37) {
                let lo = band, hi = band + 120
                let brute = (0..<m.items).filter { i in
                    let f = g.itemFrame(m, item: i)
                    return f.maxY >= lo && f.minY <= hi
                }
                #expect(Set(g.items(m, minY: lo, maxY: hi)).isSuperset(of: brute), "band \(lo)...\(hi) of \(m)")
                #expect(
                    g.items(m, minY: lo, maxY: hi).count <= brute.count + 2 * 4 + 4,
                    "returns little more than what's needed")
            }
        }
    }
}

@MainActor struct MosaicCollectionLayoutTests {
    private func makeLayout() -> (MosaicLayout, MosaicModel) {
        let model = MosaicModel()
        model.set((0..<60).map { MosaicMonthShape(items: ($0 * 7) % 40, hero: $0 % 5 != 0, leading: $0 % 2 == 0) })
        let layout = MosaicLayout(model: model, geometry: MosaicGeometry(columns: 4, tile: 90, gap: 3))
        layout.prepare()
        return (layout, model)
    }

    @Test func elementsInARectMatchBruteForce() {
        let (layout, model) = makeLayout()
        let total = layout.collectionViewContentSize.height
        // Every element of every month, found without the binary search.
        var all: [UICollectionViewLayoutAttributes] = []
        for s in model.months.indices {
            all.append(
                layout.layoutAttributesForSupplementaryView(
                    ofKind: UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: s))!)
            if let hero = layout.layoutAttributesForSupplementaryView(
                ofKind: MosaicLayout.heroKind, at: IndexPath(item: 0, section: s))
            {
                all.append(hero)
            }
            for i in 0..<model.months[s].items {
                all.append(layout.layoutAttributesForItem(at: IndexPath(item: i, section: s))!)
            }
        }
        for y in stride(from: -50 as CGFloat, to: total + 100, by: 613) {
            let rect = CGRect(x: 0, y: y, width: 400, height: 800)
            let expected = Set(
                all.filter { $0.frame.intersects(rect) }.map {
                    "\($0.representedElementKind ?? "cell")-\($0.indexPath)"
                })
            let got = (layout.layoutAttributesForElements(in: rect) ?? []).map {
                "\($0.representedElementKind ?? "cell")-\($0.indexPath)"
            }
            #expect(Set(got) == expected, "rect at \(y)")
            #expect(got.count == Set(got).count, "no element twice")
        }
    }

    @Test func sectionsAreFoundByOrigin() {
        let (layout, model) = makeLayout()
        #expect(layout.section(containing: -10) == 0)
        #expect(layout.section(containing: 0) == 0)
        var y: CGFloat = 0
        for (s, m) in model.months.enumerated() {
            #expect(layout.section(containing: y) == s)
            y += layout.geometry.sectionHeight(m, first: s == 0)
            #expect(layout.section(containing: y - 0.5) == s)
        }
        #expect(layout.section(containing: y + 1000) == model.months.count - 1)
    }

    @Test func aPointInAHeroFindsItsMonth() throws {
        let (layout, _) = makeLayout()
        let hero = try #require(
            layout.layoutAttributesForSupplementaryView(
                ofKind: MosaicLayout.heroKind, at: IndexPath(item: 0, section: 3)))
        #expect(layout.heroSection(at: CGPoint(x: hero.frame.midX, y: hero.frame.midY)) == 3)
        #expect(layout.heroSection(at: CGPoint(x: hero.frame.midX, y: hero.frame.minY - 5)) == nil)
        // Month 0 has no hero.
        #expect(
            layout.layoutAttributesForSupplementaryView(
                ofKind: MosaicLayout.heroKind, at: IndexPath(item: 0, section: 0)) == nil)
    }

    @Test func outOfRangePathsGiveNothing() {
        let (layout, _) = makeLayout()
        #expect(layout.layoutAttributesForItem(at: IndexPath(item: 999, section: 1)) == nil)
        #expect(layout.layoutAttributesForItem(at: IndexPath(item: 0, section: 999)) == nil)
    }
}

struct HeroNearestCenterTests {
    @Test func picksTheTwoNearestTheCenterAmongHeroesWithSeveralPicks() {
        let heroes: [(id: String, picks: Int, midY: CGFloat)] = [
            ("a", 3, 100), ("b", 3, 380), ("c", 2, 450), ("d", 3, 1200), ("e", 1, 400),
        ]
        #expect(HeroClock.nearestCenter(heroes, viewportHeight: 800) == ["b", "c"])
    }
}
