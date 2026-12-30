# Plan: Bento on iPad

> Built, and replaced on 2026-12-30 by [photos first](home-bento-ipad-photos-plan.md). The spec linked below describes the new page.

Built [home-bento-ipad.md](home-bento-ipad.md) as it was on 2026-12-27. **One task per session**, in order. Each ends with the tests for
what changed, all unit tests once, swift-format, a commit on `v1` and a report.

The iPhone must look and behave exactly as it does now, in both layouts and also on its side. So must Charms on iPad.

## Where things are

- **Which page shows:** `Features/Home/HomeView.swift`. Today iPad's Bento is `PadHomeView` in `Features/Home/PadHome.swift`: hero, `SpellDeckView(columns: 4)` and
  a `TimelineGrid`. An iPhone with regular width uses it too, and keeps it.
- **The tiles:** `SpellDeckView` in `Features/Home/Spells/SpellDeck.swift` makes each spell's card from a `SpellTileSize`; `\.spellTileHeight` tells a
  card its real height. `SpellBentoDeck.swift` places and edits them on iPhone; rules in `Derive/SpellBento.swift`.
- **Holding and dragging:** `Features/Home/HomeHold.swift`. **Edit bar:** `HomeEditBar.swift`, `SpellEditChrome.swift`.
- **Saved choices:** `SpellPreferences` in `Derive/Spells.swift`; `TableMovesStore` in `Derive/TableMoves.swift` shows how iPad-only places are saved.
  `TableObject` already names Today and each spell.
- **Pages out of objects:** `Features/Home/Table/PadHole.swift`, `Derive/PadHoleShape.swift`, `Router.padHole`, `BackOrb` in `App/DialBar.swift`.

## Task 1: The grid

- **Pure rules, tested,** in a new file in `Derive/`: the spots for a number of tiles, wide and tall; their frames for a window; the first order. Test for 1 to 11
  tiles that the spots cover all 24 cells once, that the number of spots is right, and that every spell in `SpellID.activeOrder` has a place in the first
  order. Test frames from 744 × 1133 to 1376 × 1032, and the 110 pt floor.
- **The page:** a new view for iPad's Bento in regular width, with the header, the Today tile and the spells' tiles in the first order. `HomeView` uses it when the
  device is an iPad; the floating Search button doesn't show with it. Check every card in every shape it can get: 1 × 1, 1 × 2, 2 × 1, 2 × 2 and larger.
- Years ago today's nested years on iPad's Bento. Pointer and focus as in the spec.
- All photos opens from its button, for now the usual way. So do the other pages.
- "Edit" opens the bar, where hiding, + and the layout switch work. Tiles can't be moved yet.
- Update what `docs/v1-spec.md` (5.2) and `docs/spells/home-bento-arrange.md` say about iPad.

## Task 2: Moving tiles

- **Pure, tested:** the order after a trade, always from the order at lifting; Move earlier and later; hidden and unavailable spells keep their places
  in the saved order; reading and writing it, with unknown ids kept but ignored.
- Hold, drag, drop, Tidy up and VoiceOver's actions as in the spec. Share what is the same with `SpellBentoDeck` instead of copying it, without iPad branches in
  the iPhone's packing.
- The order has a key of its own and is not in `SyncPreferences`. Test that moving a tile here leaves the iPhone's order and sizes alone.

## Task 3: Pages out of their tiles

- `PadHole` knows only the table now. Let it ask whichever layout is in front where something is, so both use the same code. Nothing about Charms may change.
- Tiles and the All photos button open and close through it. After hiding, turning or resizing, a page closes onto the tile where it is now, or fades.
- Remove what nothing uses any more: the hero styles and their Developer setting, and the parts of `PadHome.swift` an iPhone with regular width doesn't need. Search
  for each first.
- Update the caption of "Open tiles with animation" on iPad, which names only Charms, and the status below.

## Status

- Task 1: built (the grid, its header and tiles, Edit with hiding and +). Not yet tried on an iPad.
- Task 2: built (moving tiles by hold and drag, Tidy up, VoiceOver's moves, + putting a spell back where it was). Not yet tried on an iPad.
- Task 3: built (pages open out of their tiles and All photos out of its button; the second hero style and its setting are gone). Not yet tried on an
  iPad.
