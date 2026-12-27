import Testing
import Foundation
import CoreGraphics
@testable import SpellBook

/// The two design windows, the smallest and largest iPads and resized windows in between.
struct PadTableTests {
    private let objects = Set([TableObject.today, .allPhotos] + SpellID.activeOrder.map(TableObject.spell))

    private func table(_ width: CGFloat, _ height: CGFloat) -> PadTable {
        let size = CGSize(width: width, height: height)
        return PadTable(size: size, safe: CGRect(x: 0, y: 24, width: width, height: height - 44))
    }

    @Test func everyActiveSpellHasItsOwnSpotAndGetsTheLampAtItsCenter() {
        for width in [744, 820, 834, 1024, 1133, 1180, 1194, 1366, 1376] {
            for height in [744, 820, 834, 1024, 1032, 1133, 1180, 1366, 1376] {
                let pad = table(CGFloat(width), CGFloat(height))
                let layout = pad.layout(objects, moves: TableMoves())
                #expect(Set(layout.places.map(\.object)) == objects)
                #expect(layout.places.count == objects.count)
                #expect(layout.scale <= 1.3)
                for place in layout.places {
                    let frame = CGRect(origin: .zero, size: layout.footprint(place))
                    #expect(
                        CGRect(origin: .zero, size: pad.size).contains(
                            frame.offsetBy(dx: place.center.x - frame.midX, dy: place.center.y - frame.midY)))
                    #expect(layout.nearest(to: place.center) == place.object)
                    #expect(layout.nearest(to: place.center, resting: true) == place.object)
                    #expect(PadTable.light(place.center, on: place, scale: layout.scale) == 1)
                }
            }
        }
    }

    @Test func missingSpellsLeaveTheirSpotsEmpty() throws {
        for pad in [table(1180, 820), table(820, 1180)] {
            let all = pad.layout(objects, moves: TableMoves())
            let few = pad.layout([.today, .allPhotos], moves: TableMoves())
            #expect(few.places == all.places.filter { $0.object == .today || $0.object == .allPhotos })
            #expect(
                few.place(of: .today)?.center
                    == (pad.board == .wide ? CGPoint(x: 590, y: 358) : CGPoint(x: 410, y: 398)))
            let palette = try #require(all.place(of: .spell(.colorOfYear)))
            #expect(pad.titleWidth <= palette.center.x - palette.size.width / 2)
            let below = try #require(few.place(of: .today))
            #expect(pad.nameY(below, height: 44, gap: -4) > below.center.y)
            let box = try #require(few.place(of: .allPhotos))
            #expect(pad.nameY(box, height: 44, gap: 8) < box.center.y)
        }
        #expect(table(820, 820).board == .wide)
        #expect(table(1640, 2360).scale == 1.3)
    }

    @Test func aDropStaysInsideTheSafeAreaAfterResizing() throws {
        let pad = table(1180, 820)
        let original = pad.layout(objects, moves: TableMoves())
        let place = try #require(original.place(of: .spell(.spin)))
        let shifted = original.moving(place, by: CGSize(width: -118, height: -82), in: TableMoves())
        let larger = table(1298, 984).layout(objects, moves: shifted)
        let slide = try #require(larger.place(of: place.object))
        #expect(abs(slide.center.x - slide.home.x + 129.8) < 0.001)
        #expect(abs(slide.center.y - slide.home.y + 98.4) < 0.001)
        for corner in [-5000.0, 5000] {
            let moves = original.places.reduce(TableMoves()) {
                original.moving($1, by: CGSize(width: corner, height: corner), in: $0)
            }
            for window in [pad, table(1133, 744), table(1376, 1032)] {
                let moved = window.layout(objects, moves: moves)
                for item in moved.places {
                    let size = moved.footprint(item)
                    let rect = CGRect(origin: .zero, size: size).offsetBy(
                        dx: item.center.x - size.width / 2, dy: item.center.y - size.height / 2)
                    #expect(window.safe.insetBy(dx: -0.001, dy: -0.001).contains(rect))
                }
            }
        }
    }

    @Test func theNearerEdgeWinsAndHesitationKeepsTheLight() throws {
        let pad = table(1180, 820)
        let layout = pad.layout([.today, .allPhotos], moves: TableMoves())
        let pile = try #require(layout.place(of: .today))
        let box = try #require(layout.place(of: .allPhotos))
        let edge = CGPoint(x: 440, y: 523)
        #expect(layout.nearest(to: edge) == .today)
        #expect(PadTable.distance(edge, to: pile) == 0)
        #expect(
            hypot(edge.x - box.center.x, edge.y - box.center.y) < hypot(edge.x - pile.center.x, edge.y - pile.center.y))
        #expect(layout.nearest(to: .zero) == nil)
        #expect(layout.nearest(to: .zero, resting: true) != nil)
        let path: [CGPoint] = (0...1000).map { step in
            let part = CGFloat(step) / 1000
            return CGPoint(
                x: pile.center.x + part * (box.center.x - pile.center.x),
                y: pile.center.y + part * (box.center.y - pile.center.y))
        }
        let boundary = path.first { layout.nearest(to: $0) == .allPhotos }
        let here = try #require(boundary)
        #expect(layout.nearest(to: here, keeping: .today) == .today)
        #expect(layout.nearest(to: box.center, keeping: .today) == .allPhotos)
        #expect(PadTable.light(CGPoint(x: pile.center.x + 260, y: pile.center.y), on: pile, scale: 1) == 0.5)
        #expect(PadTable.light(CGPoint(x: pile.center.x + 520, y: pile.center.y), on: pile, scale: 1) == 0)
    }

    @Test func aStackAtOneCenterLightsTheLastObjectPutDown() throws {
        let pad = table(1180, 820)
        let original = pad.layout(objects, moves: TableMoves())
        let box = try #require(original.place(of: .allPhotos))
        let pile = try #require(original.place(of: .today))
        let offset = CGSize(width: pile.center.x - box.center.x, height: pile.center.y - box.center.y)
        let stacked = original.moving(box, by: offset, in: TableMoves())
        let layout = pad.layout(objects, moves: stacked)
        #expect(layout.nearest(to: pile.center, resting: true) == .allPhotos)
        let again = pad.layout(objects, moves: stacked.putting(.today, at: .zero))
        #expect(again.nearest(to: pile.center, resting: true) == .today)
    }

    @Test func onlyASidewaysDragBelongsToThePile() {
        #expect(PadTable.pileSwipe(CGSize(width: -24, height: 6)))
        #expect(!PadTable.pileSwipe(CGSize(width: 6, height: -24)))
    }
}
