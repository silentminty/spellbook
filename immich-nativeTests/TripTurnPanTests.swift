import CoreGraphics
import Testing

@testable import immich_native

struct TripTurnPanTests {
    @Test func theEdgeIsForTheSwipeBack() {
        #expect(TripTurnPan.isAtEdge(0, width: 400, rightToLeft: false))
        #expect(!TripTurnPan.isAtEdge(60, width: 400, rightToLeft: false))
        #expect(!TripTurnPan.isAtEdge(400, width: 400, rightToLeft: false))
        #expect(TripTurnPan.isAtEdge(400, width: 400, rightToLeft: true))
        #expect(!TripTurnPan.isAtEdge(0, width: 400, rightToLeft: true))
    }
}
