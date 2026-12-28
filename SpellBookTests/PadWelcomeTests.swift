import CoreGraphics
import Testing

@testable import SpellBook

struct WelcomeRoundTests {
    @Test func goesAroundOnceAndEndsOnToday() {
        let all = [.today, .allPhotos] + SpellID.activeOrder.map(TableObject.spell)
        let stops = WelcomeRound.stops(all)
        #expect(
            stops == [
                .spell(.passport), .spell(.impossibleDay), .spell(.spin), .spell(.wideWorld), .spell(.lastTrip),
                .allPhotos, .spell(.livePortraits), .spell(.peopleOverTime), .spell(.yearsAgoToday), .spell(.silver),
                .spell(.colorOfYear), .today,
            ])
    }

    @Test func skipsObjectsThatAreNotThere() {
        #expect(WelcomeRound.stops([.today, .spell(.spin), .allPhotos]) == [.spell(.spin), .allPhotos, .today])
        #expect(WelcomeRound.stops([.today]).isEmpty)
    }

    @Test func setsOffOnlyOnce() {
        var round = WelcomeRound()
        let first = round.start()
        let again = round.start()
        round.finish()
        let after = round.start()
        #expect(first && !again && !after)
    }

    @Test(arguments: WelcomeRound.End.allCases)
    func everythingEndsItForGood(end: WelcomeRound.End) {
        for going in [false, true] {
            var round = WelcomeRound()
            if going { _ = round.start() }
            let left = round.end(end)
            let restarted = round.start()
            #expect(left == (end == .leftApp ? .today : nil))
            #expect(round.phase == .over)
            #expect(!restarted)
        }
    }

    @Test func leavingTheAppAfterwardsKeepsTheLampWhereItIs() {
        var round = WelcomeRound()
        round.finish()
        let left = round.end(.leftApp)
        #expect(left == nil)
    }
}

struct PadHoleShapeTests {
    private let window = CGRect(x: 0, y: 0, width: 1180, height: 820)

    private func place(_ object: TableObject, tilt: Double = 0) -> SpellTable.Place {
        SpellTable.Place(
            object: object, center: CGPoint(x: 500, y: 400), size: CGSize(width: 200, height: 231), tilt: tilt,
            home: CGPoint(x: 500, y: 400), rank: nil)
    }

    @Test(arguments: [SpellID.passport, .impossibleDay, .silver])
    func roundThingsGetACircle(spell: SpellID) {
        let shape = PadHoleShape.over(place(.spell(spell)), scale: 1)
        #expect(shape.isCircle)
        #expect(shape.size.width < 200 * 1.05)
    }

    @Test func otherThingsGetTheirTurnedRectangle() {
        let shape = PadHoleShape.over(place(.spell(.lastTrip), tilt: -3), scale: 1)
        #expect(!shape.isCircle)
        #expect(shape.tilt == -3)
        #expect(shape.size == CGSize(width: 210, height: 231 * 1.05))
    }

    @Test(arguments: [TableObject.spell(.passport), .spell(.lastTrip), .allPhotos])
    func grownItCoversTheWindow(object: TableObject) {
        let small = PadHoleShape.over(place(object, tilt: 5), scale: 1)
        let full = small.moved(1, to: small.covering(window))
        // Just inside the corners, which the window's own rounded corners cut away.
        let inset = window.insetBy(dx: 1, dy: 1)
        for point in [
            CGPoint(x: inset.minX, y: inset.minY), CGPoint(x: inset.maxX, y: inset.minY),
            CGPoint(x: inset.minX, y: inset.maxY), CGPoint(x: inset.maxX, y: inset.maxY),
        ] {
            #expect(full.path.contains(point))
        }
        #expect(small.moved(0, to: small.covering(window)) == small)
        #expect(full.isCircle == small.isCircle)
    }

    @Test func aBentoTileGetsItsOwnUprightRectangle() {
        let frame = CGRect(x: 28, y: 130, width: 176, height: 160)
        let shape = PadHoleShape.over(frame, corner: PadBento.radius)
        #expect(shape.center == CGPoint(x: 116, y: 210))
        #expect(shape.size == frame.size)
        #expect(shape.corner == PadBento.radius)
        #expect(shape.tilt == 0)
    }

    /// A square tile and the All photos pill are not circles: they grow to the window's rectangle.
    @Test(arguments: [CGSize(width: 160, height: 160), CGSize(width: 130, height: 52)])
    func bentoHolesGrowAsRectangles(size: CGSize) {
        let shape = PadHoleShape.over(CGRect(origin: CGPoint(x: 900, y: 8), size: size), corner: PadBento.radius)
        #expect(!shape.isCircle)
        let full = shape.covering(window)
        #expect(full.size == window.size)
        #expect(full.corner == 0)
    }
}
