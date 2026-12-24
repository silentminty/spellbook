import Testing
@testable import immich_native

struct SpellLoreTests {
    @Test func everySpellHasAnEmblem() {
        #expect(SpellID.allCases.count == 13)
        for id in SpellID.allCases { #expect(!SpellLore.emblem(id).isEmpty) }
    }
}
