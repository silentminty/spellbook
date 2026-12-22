import Testing
@testable import immich_native

struct SpellLoreTests {
    @Test func ordinalWords() {
        #expect(SpellLore.ordinal(0) == "The first spell")
        #expect(SpellLore.ordinal(12) == "The thirteenth spell")
        #expect(SpellLore.ordinal(13) == "Spell 14")
    }

    @Test func everySpellHasLore() {
        #expect(SpellID.allCases.count == 13)
        for id in SpellID.allCases {
            #expect(!SpellLore.blurb(id).isEmpty)
            #expect(!SpellLore.emblem(id).isEmpty)
            let (dark, light) = SpellLore.inks(id)
            #expect(dark != light)
        }
        #expect(Set(SpellID.allCases.map { SpellLore.blurb($0) }).count == 13)
    }

    @Test func mockupInks() {
        #expect(SpellLore.inks(.silver) == (0x59616B, 0xD8DDE2))
        #expect(SpellLore.inks(.livePortraits) == (0x7A5520, 0xF3D48A))
    }

    @Test func livePortraitsBlurbDescribesTheWall() {
        #expect(SpellLore.blurb(.livePortraits) == "Your Live Photos on a wall. The one in front of you wakes.")
    }

    @Test func layoutStyleTitlesAndFallback() {
        #expect(SpellLayoutStyle(rawValue: "book") == .book)
        #expect(SpellLayoutStyle(rawValue: "reading") == .reading)
        #expect(SpellLayoutStyle(rawValue: "nonsense") == nil)
        #expect(SpellLayoutStyle.book.title == "Book")
        #expect(SpellLayoutStyle.reading.title == "Reading")
    }
}
