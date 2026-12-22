# Plan: Palette

Approved 2026-12-21. Builds what `docs/spells/palette.md` describes; that document is the source of truth.
Do **one task per session**, in order. Each task ends with: build check, unit tests, install on the owner's phone,
update the code notes it touches, commit on `v1` (only its own files), report, stop. Test on the simulator with
`Tools/MockServer` only; no simulator screenshots or visual checks: the owner tests on the phone.

## Where things are today

- Spell id `SpellID.colorOfYear` (raw value `color-of-year`, title "Color of your year") in
  `immich-native/Derive/Spells.swift`; month groups `Spells.colorOfYear(_:today:)` and its availability there
  (tests: `immich-nativeTests/SpellsTests.swift`). Emblem and one-line lore in `Derive/SpellLore.swift`.
- Card: `Features/Home/Spells/ColorOfYearCard.swift` (12 bars); subtitle `SpellSubtitle.colorOfYear`; data built in
  `SpellDeckData.build` (`SpellDeck.swift`) with averaged colors from `Derive/MonthColors.swift`.
- Tap: `SpellCaster.cast` / `SpellCaster.openMonth` set `router.allPhotosMonth` and switch to All photos.
- Color extraction: `Palette.extract` and `Palette.greyness` in `DesignSystem/AmbientBackground.swift` (grey photos
  get a curated stand-in palette there).
- A spell page to copy the shape of: `Features/Home/Spells/YearsAgoTodayView.swift` (route
  `Route.yearsAgoToday` in `App/Router.swift`, destinations in `App/RootView.swift` and `App/PadRootView.swift`,
  `BackTarget`, `BackOrb`, `router.openAllPhotos(on:)`, `router.openViewer`).

## Tasks

### Task 1: Rules (pure logic + tests)
- Rename the title to "Palette" (`SpellID.title`); keep the id and raw value. Availability reason: "Needs a photo
  from this year". Update any test that checks the old title.
- A pure, `Sendable` year model (new file, e.g. `Derive/SpellPalette.swift`) built from the library's assets and a
  year (plus `today` for "ahead" months):
  - 12 months, each `.painted`, `.empty` (past, no photos) or `.ahead` (after today's month in the current year).
    For a past year no month is ahead.
  - Per painted month: assets (newest first), count, favorites count, top 2 cities by count, the standout photo
    and why it was picked (favorite, or busiest day with that day's date), and its 3 colors as `0xRRGGBB`.
  - Standout rule and colors exactly as in the spell document (most colorful favorite → most colorful photo of the
    busiest day; ties newer; no thumbhash skipped; none at all → newest, neutral warm grey).
  - Colors "as they are": add an option to `Palette.extract` (or a sibling function) that skips the curated
    stand-in palettes for grey photos. Home's ambient glow keeps its current behavior.
  - Year stats: photos and videos, video count and total length, favorites, cities, countries, busiest day and
    its count, longest streak (consecutive local days with photos), the year's first (new country, else change vs
    the same span of last year, else none).
  - Years that have photos, newest first (for the year arrows).
- Building it must be cheap enough to run off the main actor for 30k–100k assets (one pass over the assets; decode
  thumbhashes only for candidates; `Palette.greyness` is already cached).
- Unit tests for every rule: month states (January, mid-year, past year, empty past month), standout order and
  ties, grey photo keeps grey colors, no thumbhash, stats (streak across a month boundary, busiest day, first
  country, change vs last year), trashed assets ignored, the wall-clock (`LocalClock`) case.
- No UI changes yet (the card keeps working on the old data).

### Task 2: The page
- New route `Route.palette(year: Int)` with its `BackTarget` (the spell's emblem and "Palette"), destinations on
  iPhone and iPad. Card tap and the Book / Sky / Reading / Arrange cast open it for the current year.
- Build the Task 1 model off the main actor; rebuild when the library changes or the year changes.
- Layout as in the spell document: thin "2026 palette" title, count and the year's first under it; the 13-chip
  fan (month chips, then the label chip) on a pivot; tap to pull a chip out; the current month pulled out on
  open. Unpainted chips for empty and ahead months.
- Pulled-out month: the chip's top crossfades into the standout's thumbnail; month name, stats line, source line,
  a strip of 5 photos (tap → Viewer over the month's photos).
- Label chip: "2026 in numbers" with the 6 stat tiles.
- Year arrows (top trailing; first built as a menu, changed to arrows 2026-12-21): step to the older / newer year with
  photos; switching rebuilds the page for that year.
- Bottom: `BackOrb` leading; "Open <Month>" glass pill in the middle (All photos at that month pushed on top,
  through a month-level variant of `router.openAllPhotos`); leave the trailing spot for Task 3's share orb.
- iPad: same page, wider (spell document, iPad).
- VoiceOver labels, Reduce Motion (crossfades, no fan-out) and 44 pt targets as in the spell document.

### Task 3: Home card, share, docs
- Card: a small fan of chips in all three sizes, fanning out when it loads (spell document, Home card), with the
  standout colors from Task 1; reuse the page's chip view. The Book page, Sky star and Arrange preview follow.
  The fan-out is a system-run animation, once per Home appearance; none under Reduce Motion.
- Usual bento size small instead of wide (`SpellBento` in `Derive/SpellBento.swift`; update its tests). Wide art
  stays for a lone small stretched to wide.
- Share orb on the page: renders the title, the fan and the year in numbers to an image (`ImageRenderer`) and
  shares it.
- Remove what no longer has a caller (the old bar taps and `SpellCaster.openMonth`, if unused). Keep
  `MonthColors` (All photos uses it).
- Update `docs/v1-spec.md` §5.2: the spells table row (name, card, tap) pointing at `spells/palette.md`, and the
  default order line, and the Bento layout line's usual sizes (Palette moves from `wide` to `small`).

## Status

- Task 1 complete in `3910c3d`. Unit tests pass on the iOS 27.2 simulator (230 tests).
- Task 2 complete in `19f6510`. Unit tests pass on the iOS 27.2 simulator (234 tests).
- Task 3 complete in `72f2d6a`. Unit tests pass on the iOS 27.2 simulator (234 tests).
