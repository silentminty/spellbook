import CoreGraphics
import Testing
@testable import immich_native

struct DaydreamFramingTests {
    private func face(_ x: Double, _ width: Double = 0.06) -> CGRect { CGRect(x: x, y: 0.3, width: width, height: width * 1.3) }

    /// The part of the photo that ends up on screen, from left to right.
    private func shown(_ faces: [CGRect], width: Double) throws -> ClosedRange<Double> {
        let focus = try #require(DaydreamFraming.focus(on: faces, visible: CGSize(width: width, height: 1)))
        let start = min(1 - width, max(0, focus.x - width / 2))
        return start...(start + width)
    }

    private func holds(_ range: ClosedRange<Double>, _ face: CGRect) -> Bool {
        range.contains(face.minX) && range.contains(face.maxX)
    }

    private func cuts(_ range: ClosedRange<Double>, _ face: CGRect) -> Bool {
        !holds(range, face) && face.maxX > range.lowerBound && face.minX < range.upperBound
    }

    @Test func groupThatFitsIsCentered() throws {
        let range = try shown([face(0.5), face(0.7)], width: 0.4)
        #expect(abs((range.lowerBound + range.upperBound) / 2 - 0.63) < 0.001)
    }

    @Test func twoPeopleNearTheEdgeAreBothWhole() throws {
        let pair = [face(0.02), face(0.25, 0.1)]
        let range = try shown(pair, width: 0.4)
        #expect(pair.allSatisfy { holds(range, $0) })
    }

    @Test func wideGroupKeepsTheLargestAndAsManyOthersAsFit() throws {
        let largest = face(0.1, 0.09)
        let row = [largest, face(0.24), face(0.36), face(0.6), face(0.7), face(0.8), face(0.9)]
        let range = try shown(row, width: 0.36)
        #expect(holds(range, largest))
        #expect(row.count { holds(range, $0) } == 3)
        #expect(!row.contains { cuts(range, $0) })
    }

    @Test func movesAsideRatherThanCuttingSomeoneInHalf() throws {
        let main = face(0.4, 0.12), neighbor = face(0.62, 0.1)
        let range = try shown([main, neighbor], width: 0.3)
        #expect(holds(range, main))
        #expect(!cuts(range, neighbor))
    }

    @Test func aFaceLargerThanTheScreenIsCentered() throws {
        let range = try shown([face(0.3, 0.4), face(0.9, 0.05)], width: 0.3)
        #expect(abs((range.lowerBound + range.upperBound) / 2 - 0.5) < 0.001)
    }

    @Test func backgroundFacesDontCount() {
        let people = [face(0.2, 0.2), face(0.5, 0.12)], stranger = face(0.9, 0.03)
        #expect(DaydreamFraming.foreground(people + [stranger]) == people)
        #expect(DaydreamFraming.focus(on: [], visible: CGSize(width: 0.5, height: 1)) == nil)
    }
}
