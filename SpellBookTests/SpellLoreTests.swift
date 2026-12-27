import Testing
@testable import SpellBook

struct SpellLoreTests {
    @Test func everySpellHasAnEmblem() {
        #expect(SpellID.allCases.count == 13)
        for id in SpellID.allCases { #expect(!SpellLore.emblem(id).isEmpty) }
    }
}
