# Arranging Home in place (Bento)

The Hold to arrange sheet goes away. Bento is arranged right on Home, like the iPhone Home Screen. The Table (shown as "Charms") gets the same idea in
its own way: see "Editing the table" in `home-table.md`.

## What it does

- **Start:** touch and hold any tile (0.5 s, light haptic), or tap the quiet "Edit" button centered under the last tile, where the Table
  has it too (it replaces "Hold to arrange"). It is there also when every spell is hidden.
  Every tile wiggles. The held tile lifts at once and can be dragged without letting go. Once editing, 0.2 s is enough to pick a tile up, and a
  swipe still scrolls.
- **Move:** drag a tile; the others make room as it passes. What you see while dragging is what you get when you let go. Near the top or bottom
  edge, or just above the edit bar, the page scrolls along. The tile stays put while the finger is on it, and otherwise goes where packing puts it under the finger,
  as few places away as it can; above the deck it goes first, below it last. In a gap, or where no place would bring it under the finger
  (part of a taller neighbor), nothing moves yet, so tiles don't jump back and forth (`SpellBento.dragging`).
- **Hide:** a glass minus on the tile's top leading corner. The tile shrinks away and the others close up. No question first, because
  the + brings it back.
- **Resize:** a handle on the bottom trailing corner. Dragging it right or down steps up through small, wide and large (left or up steps back), with a
  selection tick at each. A small tile without a partner is already drawn wide, so its first step changes the saved size only.
- **Edit bar:** glass, at the bottom of the iPhone's screen while editing, in place of the search button and within reach of the
  thumb. The date and the title stay. iPad has the bar at the top, where the header and the floating Search button step aside until
  editing ends. It has **+**, the **Bento · Charms** switch (iPhone only) and **Done**.
- **+** opens a small glass tray, above the bar on iPhone and below it on iPad, of the spells that aren't on Home. Tapping a hidden one puts it back at the end. Spells the library has no data for
  yet are dimmed, with the reason ("Needs 5 favorites"). Put-away spells aren't listed.
- **End:** Done, a tap on an empty spot, leaving Home, or the app going to the background. Everything is saved as it happens.
- While editing, tiles don't open, their own swipes are off, and their motion rests.

## No more "Today's spell"

- The daily pick and its chip are removed. A tile's size is the one you gave it, and it stays.
- **Until you change something:** Years ago today is large, and every other spell has its usual size.
- There may be several large tiles, or none.
- Packing stays pure (`SpellBento`), follows the saved order, and leaves no holes: a small tile pairs with the next small one, and one
  without a partner is drawn wide until it gets one. Its saved size stays small.
- iPad keeps its four columns: a large tile is 2 × 2 with the next units beside it, wherever it comes in the order. Two large tiles in a
  row stand side by side. The other units go two to a row without reaching past a large tile, so one left over before it spans the row
  (a pair of small ones becomes two wide).
- Side by side on a narrow iPad, a large Years ago today is only as wide as two units and 204 pt tall: its prints move to the corner above
  the title.

## Saving and syncing

- Order and hidden spells keep their keys, so nobody loses their arrangement. Sizes are a new value, saved by spell id. Unknown ids and unknown sizes are
  kept but ignored.
- Sizes sync like the order does, as an optional field: a document without it means the usual sizes, and it must never make an older
  document unreadable.
- A synced change that arrives while editing waits until editing ends.

## Accessibility

- VoiceOver: each tile has the actions Move earlier, Move later, Hide, and Make small, wide or large, without starting to edit.
- Reduce Motion: no wiggle; the minus and the handle show that Home is being edited. Moves crossfade.
- The minus and the handle have touch areas of at least 44 × 44 pt and don't cover each other on a small tile.

## Smoothness

The wiggle is a system-run animation on each tile's layer, never a redraw per frame. Only order, size and lifted-tile changes update views.

## Tasks

Start after Task 6 of `home-table-plan.md`. One task per session; the same rules apply.

- **Task A, sizes and rules:** saved and synced sizes; packing by saved size with any number of large tiles, for 2 and 4 columns; where a dragged
  tile lands; removing `todaysSpell`, the chip and "Today's spell" from VoiceOver labels. All pure rules tested. The old sheet still works.
- **Task B, editing in place:** everything under "What it does", on iPhone and iPad, with accessibility. Then delete the sheet (`SpellArrangeView`, its
  previews and helpers nothing else uses), update `docs/v1-spec.md` 5.2, and the lines in the other spell documents that name Hold to arrange
  or "Today's spell".

## Decisions

- 2026-12-24: the owner doesn't want the Hold to arrange sheet; Bento is arranged in the iOS style, and the Table in the same spirit.
- 2026-12-24: the daily "Today's spell" is dropped, because it would keep undoing the layout.
- 2026-12-24: on iPhone the edit bar moved from the top to the bottom, for use with one hand.
