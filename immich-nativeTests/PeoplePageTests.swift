import CoreGraphics
import Testing
@testable import immich_native

struct PeoplePageTests {
    @Test func portraitSetsFaceSizeAndPositionWhenTheImageCanCoverTheViewport() {
        let face = CGRect(x: 0.4, y: 0.25, width: 0.1, height: 0.16)
        let viewport = CGSize(width: 360, height: 620)
        let frame = PeoplePortraitPlacement.frame(image: CGSize(width: 1200, height: 1000),
                                                  viewport: viewport, face: face, eyes: nil)

        #expect(abs(frame.width * face.width - 120) < 0.001)
        #expect(abs(frame.minX + frame.width * face.midX - 180) < 0.001)
        #expect(abs(frame.minY + frame.height * face.midY - 620 * 0.38) < 0.001)
        #expect(frame.contains(CGRect(origin: .zero, size: viewport)))
    }

    @Test func aFaceNearTheEdgeNeverPullsTheImageOffTheViewport() {
        let viewport = CGSize(width: 720, height: 430)
        let frame = PeoplePortraitPlacement.frame(image: CGSize(width: 600, height: 900),
                                                  viewport: viewport,
                                                  face: CGRect(x: 0.83, y: 0.87, width: 0.15, height: 0.12),
                                                  eyes: nil)

        #expect(frame.minX <= 0)
        #expect(frame.minY <= 0)
        #expect(frame.maxX >= viewport.width)
        #expect(frame.maxY >= viewport.height)
        #expect(abs(frame.maxY - viewport.height) < 0.001)
    }

    @Test func knownEyesRefineAlignmentWithinTheFaceBox() {
        let face = CGRect(x: 0.34, y: 0.31, width: 0.12, height: 0.16)
        let image = CGSize(width: 1000, height: 1000)
        let viewport = CGSize(width: 390, height: 620)
        let eyes = CGPoint(x: 0.41, y: 0.35)
        let frame = PeoplePortraitPlacement.frame(image: image, viewport: viewport, face: face, eyes: eyes)
        let outside = PeoplePortraitPlacement.frame(image: image, viewport: viewport, face: face, eyes: .zero)
        let boxOnly = PeoplePortraitPlacement.frame(image: image, viewport: viewport, face: face, eyes: nil)

        #expect(abs(frame.minX + frame.width * eyes.x - viewport.width / 2) < 0.001)
        #expect(frame.origin != boxOnly.origin)
        #expect(outside == boxOnly)
    }

    @Test func missingFaceUsesACenteredFill() {
        let frame = PeoplePortraitPlacement.frame(image: CGSize(width: 1000, height: 500),
                                                  viewport: CGSize(width: 300, height: 400), face: nil, eyes: nil)

        #expect(frame == CGRect(x: -250, y: 0, width: 800, height: 400))
    }

    @Test func recentsStartWithRankedPeopleAndSkipPeopleNoLongerNamed() {
        let people = (1...6).map { PersonInfo(id: String($0), name: "Person \($0)", assetCount: 10 - $0) }

        #expect(PeopleRecents.row(named: people, recentIDs: []).map(\.id) == ["1", "2", "3", "4", "5"])
        #expect(PeopleRecents.row(named: people, recentIDs: ["6", "removed", "3"]).map(\.id) == ["6", "3", "1", "2", "4"])
    }
}
