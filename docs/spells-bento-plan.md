# Spells bento (SD): build plan

Approved 2026-12-21. Replaces the spell deck's single column (iPhone) and 2-column grid (iPad) with the SD "bento"
layout. Do **one task per session**, in order. Each task ends with: build check, tests, install on the owner's
phone, update the code notes it touches, commit on branch `v1`, report, stop.

## Design source

- Canvas: https://claude.ai/artifact/7EY3afEwChAPHjXVY5156e, page "Ambient glass", row "Spells v2 — how Home shows
  them" (y 14700), artboard **SD · Spells: bento, today's spell big** (`project/HomeSpellsBento.dc.html`).
- The mockup shows spells that don't exist yet (Silver, Passport, Wide world, Golden hour): ignore them. Build with the
  7 spells in `SpellID`. New spells come later, one at a time (`docs/spells-plan.md`, "Spells v2").
- Search button: plain dark-glass circle (as built in `SearchOrb`), never the glowing orb.

## What doesn't change

- Home's header, fan and day row; spells start below the fold.
- `SpellPreferences` order/hidden, availability rules, Hold to arrange (`SpellArrangeView`), the deck header and the
  "More appear as…" line, "nothing until `LibraryIndex` is ready".
- No new endpoints, no new API-key permissions.

## Layout rules

- **Tile sizes** (iPhone, 20 pt side margins, 12 pt gaps):
  - `large`: full width × 204 pt, corner radius 28. Only today's spell. Shows a small "Today's spell" glass chip
    top-leading.
  - `wide`: full width × 104 pt, radius 24.
  - `small`: half width × 160 pt, radius 24.
- **Today's spell (hero):** from the visible spells (available and not hidden), in this order:
  1. `yearsAgoToday` if visible.
  2. Otherwise `visible[dayNumber % visible.count]`, where `dayNumber` is whole days since a fixed date for today's
     wall-clock date (`LocalClock`), so it changes once a day and is stable within a day.
  3. No visible spells → no hero.
  (Later spells add "something new today" signals before step 2.)
- **Usual size** of each spell when it isn't the hero: `colorOfYear`, `livePortraits`, `lastTrip`, `yearsAgoToday` →
  wide; `peopleOverTime`, `spin`, `play` → small.
- **Packing:** hero first as large. Then walk the rest in saved order. A wide spell is a row of its own. A small spell
  pairs with the **next small spell later in the order** (pulled up beside it). A small with no partner left becomes
  wide. So there are never holes, and the saved order is kept as closely as pairing allows.
- Every card must render at all three sizes (any spell can be the hero; any small can be promoted to wide).

## Tasks

### Task 1: Bento rules (pure logic + tests) — **done** (09cfefb)
- New `immich-native/Derive/SpellBento.swift` (pure, `nonisolated`, no SwiftUI): `SpellTileSize` (`large`, `wide`,
  `small`), `SpellID.usualSize`, a hero picker (`todaysSpell(visible:today:)`), and the packer returning rows
  (`large(SpellID)`, `wide(SpellID)`, `pair(SpellID, SpellID)`) for a visible list + hero.
- Tests in `immich-nativeTests/` (Swift Testing, like `SpellsTests.swift`): hero is Years ago today when visible;
  rotation without it (same within a day, changes the next day, wraps); empty list → no hero, no rows; packing keeps
  order, pairs smalls, pulls the next small up across a wide, promotes a lone small to wide, never repeats or drops a
  spell, hero not repeated in the rest.
- Add the file to the project (`immich-native.xcodeproj/project.xcproj`, not `project.pbxproj`) if it isn't picked up
  automatically. No UI changes.
- Code notes: add a "Bento" section to the `Spells` note (Key API) and set `verified`.

### Task 2: Bento deck on iPhone — **done** (aec9fa6)
- `SpellDeckView` lays out the rows from Task 1 when it has one column (iPhone): `large` and `wide` full width, `pair`
  as an HStack of two `small`s. Keep rise/bloom entrances, long press → Arrange, the header and the hint line.
- `SpellCardShell` takes a `SpellTileSize` (height + radius from the rules above) instead of a raw height; the hero
  gets the "Today's spell" chip.
- Each card takes `size: SpellTileSize`. In this task, give each card a **simple** layout for every size so nothing
  is clipped or overflows (title + subtitle always readable; art scaled down or trimmed). Proper art per size is Task 3.
- iPad keeps its current 2-column grid until Task 4.
- VoiceOver: each tile stays one element with the same label/actions as today; the hero's label starts with
  "Today's spell,". 44 pt targets stay. Reduce Motion as today.
- Code notes: `HomeScreen` "Spell deck" section.

### Task 3: Card art per size — **done** (3249be6)
Match the SD artboard's feel; keep each card's tap action.
- Years ago today: large = 3-photo fan on the right, title block bottom-leading over a dark left fade; wide = title
  left, small fan right.
- Color of your year: wide = title row + month bars; large = taller bars with month initials; small = 12 thin bars
  under the title.
- Live portraits: large = the current 4-frame wall; wide = 2–3 gilt frames; small = 1–2 frames.
- People over time: small = 3 overlapping bobbing faces top-leading, "People" + first names bottom; wide = 5 faces in
  a row; large = 5 bigger faces.
- Last trip: large = current route + 3 photos; wide = route strip with 3 thumbnails; small = route only + name.
- Spin: small = 3 mini reels + title; wide = current row; large = big reels.
- Play: small = `PlayKeys` (4 columns) + title; wide = current row; large = bigger keys.
- Live portraits' motion cycle and Spin's reels keep their current rules (visibility, Reduce Motion, haptics).

### Task 4: iPad bento + docs — **done** (2ea9f64)
- iPad: 4-column bento: hero 2 columns × 2 rows on the leading side, the next tiles fill the 2×2 space beside it
  (small = 1×1, wide = 2×1), then rows of 4 columns. Extend the Task 1 packer with a `columns` parameter (with tests)
  rather than a second packer. Remove `SpellDeckView(columns:)`'s old grid path and any code left unused (check with
  `grep`; list removals in the commit message).
- Docs: update `docs/v1-spec.md` §5.2 (Spells) to describe the bento; code notes `HomeScreen`, `Spells`.

### Task 5: Stand-in tiles for the new spells (added 2026-12-21) — **done** (ec5d075)
The owner wants to see the bento with the whole Spells v2 set (`docs/spells-plan.md`, "The set"). Add the six new
spells as **real spells with stand-in art**; each gets its real data and action later, one at a time.
- `SpellID` cases: `silver`, `passport`, `impossibleDay` (One impossible day), `wideWorld`, `goldenHour`,
  `whereItBegan`. Usual size: `wideWorld`, `impossibleDay` → wide; `silver`, `passport`, `goldenHour`,
  `whereItBegan` → small. Always available for now. They appear in Hold to arrange; a saved order from before gets
  the new spells appended (not lost, not crashing). Update tests that list every spell.
- Art at all three sizes, in the SD artboard's style: Silver = silver frame with a sheen sweep on a graphite tile;
  Passport = two rotated ink stamps on deep teal; Wide world = a slowly panning panorama strip under a left fade;
  Golden hour = dusk gradient with a low sun. No mockup for the other two: One impossible day = two map pins on one
  day joined by an impossible line; Where it began = a faded, sepia first-photo print. Motion stops under Reduce Motion.
- Subtitles are short descriptions, never made-up counts (the repo is public).
- Taps: Passport opens Places; One impossible day opens the One impossible day screen; the other four have no action
  yet. Tiles with no action are not buttons; VoiceOver reads "<name>, coming soon" (hero: "Today's spell, …").
- Docs: `docs/v1-spec.md` §5.2 spell list; code notes `Spells` and `HomeScreen` notes.
