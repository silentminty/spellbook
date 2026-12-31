import CoreGraphics
import Testing

@testable import SpellBook

struct KeyRingTests {
    @Test func everyPermissionHasAKeyAndTheRequiredOnesHangAtTheBottom() {
        #expect(KeyRing.keys.count == KeyPermission.all.count)
        #expect(Set(KeyRing.keys.map(\.id)) == Set(KeyPermission.all.map(\.id)))
        #expect(KeyRing.keys.prefix(3).map(\.permission.required) == [true, true, true])
        #expect(KeyRing.keys.prefix(3).map(\.angle) == [0, KeyRing.step, -KeyRing.step])
        #expect(KeyRing.keys.map { abs($0.angle) }.max() == 5 * KeyRing.step)
    }

    @Test func tapTargetsAreInsideTheDrawingAndNeverOverlap() {
        let targets = KeyRing.keys.map(KeyRing.target)
        let half = Tokens.tapTarget / 2
        for (index, target) in targets.enumerated() {
            #expect(target.x - half >= 0 && target.x + half <= KeyRing.size.width)
            #expect(target.y - half >= 0 && target.y + half <= KeyRing.size.height)
            for other in targets.dropFirst(index + 1) {
                #expect(hypot(target.x - other.x, target.y - other.y) >= Tokens.tapTarget)
            }
        }
    }

    /// The smallest iPhone's column: 320 wide with 24 at each side.
    @Test func theRingFitsTheNarrowestPage() {
        #expect(KeyRing.size.width <= 320 - 2 * 24)
    }

    @Test func aMissingKeyIsShownUntilAnotherIsPicked() {
        var statuses = Dictionary(uniqueKeysWithValues: KeyPermission.all.map { ($0.id, KeyPermission.Status.granted) })
        #expect(KeyRing.shown(picked: nil, statuses: statuses) == nil)
        #expect(KeyRing.words(for: nil, statuses: statuses).name == "11 of 11")

        statuses["asset.delete"] = .missing
        let missing = KeyRing.shown(picked: nil, statuses: statuses)
        #expect(missing?.id == "asset.delete")
        #expect(KeyRing.words(for: missing, statuses: statuses).use == "Missing: you can't delete or restore photos.")

        let picked = KeyRing.shown(picked: "asset.read", statuses: statuses)
        #expect(picked?.id == "asset.read")
        #expect(KeyRing.words(for: picked, statuses: statuses).use == "Load your library and search it. Required.")
    }
}
