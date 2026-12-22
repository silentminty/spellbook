# All photos: living mosaic (option A) — build plan

The owner picked option **A · Living mosaic** on 2026-12-21. The mockups are on the design canvas, page "Ambient glass", in the section "All photos — redesign options" (canvas `project/ApMosaic.dc.html` = the grid, `project/ApMosaicJump.dc.html` = the jump list; `project/ApThumbIndex*.dc.html` = the year tabs that Task 4 borrows from). Canvas: https://claude.ai/artifact/7EY3afEwChAPHjXVY5156e (read the files with the claude-artifacts `read_file` tool, slug `327aa200-3654-4b1c-ae68-6a841d7b7c77`).

Going back in time is the main job; browsing and cleaning up come second. iPhone first: iPad must keep working (no crashes, sensible columns) but gets its own redesign later.

## Decisions (from the owner)

1. **Zoom:** three grid levels, **Years**, **Months** (the mosaic) and **Days**, and the **jump list one step beyond Years**. Pinch works both ways along Days ↔ Months ↔ Years ↔ jump list: pinching out at Years opens the jump list, pinching in on the jump list closes it back to Years (at the year that was on top). (Updated 2026-12-21: the owner wants pinch to reach Years too.)
2. **Picker removed:** no Years · Months · Days picker in the All photos header. Tap the big month or year name to open the jump list.
3. **Live tiles:** only a few heroes. One 2×2 live tile per month crossfades through up to 3 of that month's photos. Everything else is still.
4. **Jump list:** every month as a square in the month's color (from its photos), one row per year, newest first. Brighter means more photos. Empty months are faint and disabled.
5. **Scrubber → left-edge year tabs:** a minimal version of mockup B's thumb index, on the **left** edge. It slides in while the grid scrolls, or when the user swipes in from the left edge, and fades out about 1.5 s after. It replaces the right-edge `TimelineScrubber` in All photos.
6. **Way out:** the bottom dial **always shows the sections** in Library. The zoom-level mode of the dial goes away (this also fixes the bug where Home was unreachable after scrolling).

## Look (match the mockup, in the app's existing tokens)

- **Header** (scrolls with the grid): small tracked caps label "LIBRARY · 27,412" (total count) at left, **Select** glass pill at right (44 pt). No "All photos" title, no picker, no date-range subtitle.
- **Month header** (each month in Months): the month name in **huge thin lowercase** type (about 112 pt for the first month on screen, 88 pt for the others, weight ultraLight/thin, tracking about −5, line height ≈ font size), starting slightly off the leading edge and allowed to bleed past the trailing edge. **Panorama parallax:** the word shifts horizontally with scroll (for example 0.15 × the header's distance from the top of the viewport, clamped to ±60 pt), alternating direction month to month. Not a timer. Under Reduce Motion: no shift. Below the word: "2026 · 420 photos" (year bold) at leading, at trailing "tap the month to jump" on the **first** month only. The year shows on every month header (the mockup hid it on later months; we keep it so a month is never ambiguous).
- **Years level:** keeps today's dense wall (14 columns on iPhone, 24 on iPad, 96 px thumbnails), no hero blocks and no live tiles. Its year header becomes the same huge thin type as the month words ("2024", about 112 pt, parallax as above), with "3,104 photos" under it; tapping the year opens the jump list.
- **Hero block:** the first two rows of each month are one block: a 2×2 live tile plus four normal tiles beside it (2 × 2). The hero sits on the leading side on even months and the trailing side on odd months (by month number), as in the mockup. A small dark glass chip at the hero's bottom leading corner: the app's four-point star shape (drawn as a shape, never an emoji) + the month's photo count, for example "420".
- **Tiles:** 4 columns on iPhone in Months (was 5), 3 px spacing, small radius (4 pt) to read as a mosaic; Days stays 3 columns. iPad: Months 8 columns with the same hero block, Days 6.
- **Live tile:** crossfades (about 0.8 s) between its picks every ~3 s, only while it is on screen and the grid is not scrolling; at most two heroes animate at once (the two nearest the viewport center). Under Reduce Motion it shows the first pick only. VoiceOver: one element, "Highlights of March 2024, 3 photos", activate opens the Viewer at the shown photo.
- **Jump list** (full-screen overlay over the grid, dark glass, bar stays visible below it):
  - Top row: caps label "11 YEARS · 132 MONTHS" at leading, **Done** pill at trailing.
  - Title "jump to" (about 84 pt, thin, lowercase), then one line: "Each month wears the color of its photos. Brighter months have more."
  - A row of month initials (J F M A M J J A S O N D), then one row per year: year label (40 pt wide, bold 13) + 12 squares in a grid (6 pt radius, about 28 pt tall). Today's month and the month the grid was showing get a white ring with a soft glow.
  - Under the years: quick chips "A year ago", "5 years ago", "The first photo" (glass pills, 44 pt), shown only when that month exists in the library.
  - Rows scroll if the library spans more years than fit.
  - Tapping a square closes the list and scrolls the grid to that month in Months (reuse `Router.allPhotosMonth` / `MonthJump.nearest`). Dragging a finger across a row scrubs it: the square under the finger grows slightly, light haptic per month; lifting lands there.
  - VoiceOver: each year row is one adjustable element ("2021, 3,104 photos", value = month name + count, swipe up/down moves month, double tap jumps). Squares are not separate elements.
  - Motion: opens with a short scale/fade (rows rise in a stagger of ~35 ms); crossfade only under Reduce Motion.
- **Left-edge year tabs** (Task 4): a column of slim tabs (about 32 pt wide, 22 pt visible when idle) flush with the leading edge, one per year, each filled with a vertical gradient of its 12 month colors (faint for empty months), year as "'24" rotated text. The current year's tab sticks out further (44 pt) with a soft glow. Drag along the column to fly through time: a lens bubble beside the finger shows "Mar 2021" over that month's color; light haptic per month, medium per year. Touch-and-hold a year tab (0.35 s) pulls out a glass panel of its 12 months (bar per month as wide as its count, name, count; the busiest month highlighted), as in mockup B's "year tab pulled out"; slide to a month, lift to land. The whole control has a 44 pt wide hit region. VoiceOver: one adjustable element "Timeline", value "March 2021".

## Data and performance (30k–100k assets)

- **Month colors:** one color pair per month, from up to 16 thumbhashes spread across the month, reusing the code in `SpellDeckData.monthColors` (move it to a shared helper in `Derive/` and make Home use the helper). Compute **off the main thread** from the assets the `LibraryIndex` already loads (it loads every month), and **cache on disk** keyed by bucket id + asset count, so later launches show colors immediately. Until a month's color is known, its square/tab segment uses a faint neutral fill (`white 8%`); never block the jump list on colors.
- Brightness by count: scale the color's lightness/opacity with the month's count relative to the library's busiest month (clamped, never so dark a square disappears).
- **Hero picks:** pure function, up to 3 assets per month: favorites first (images only, not videos), then fill with images spread evenly across the month; stable for the same input. The first pick takes the hero position; it is removed from the normal flow so no photo shows twice at rest. Picks 2–3 stay in the flow as well.
- Nothing O(library) on the main thread or per scroll frame. Use the existing `LayoutCache`/`TimelineBucket.version` path for the new row kinds. No `TimelineView`/per-frame redraws for the live tiles; drive them with a single timer task owned by the grid that only targets visible heroes. No per-tile blur.
- No new endpoints or API-key permissions.

## Tasks

Each task: build, run the unit tests, commit on `v1` with a clear message, update the affected code notes (`Features/AllPhotos.md`, `Derive/ZoomDial.md`, `App/DialBar.md`, new notes where needed, `verified` = new commit). **Simulator only with the mock server for any testing; no simulator screenshots or visual checks; never launch the app on the owner's phone.** Do not install on the phone until Task 4 is done.

### Task 1 — Pure rules + tests (`Derive/`)
- `MonthColors` (shared helper moved out of `SpellDeckData.monthColors`; Home keeps working) and `MonthPaletteStore`/cache design (disk cache keyed by bucket id + count; computed off main).
- `MosaicHero.picks(_ assets:) -> [Asset]` (rules above) and `MosaicHero.heroLeading(month:)`.
- `JumpList` model: years newest first, 12 months each with count, enabled flag, brightness (0…1 relative to the busiest month), the quick-chip targets ("A year ago" = same month last year, "5 years ago", "The first photo" = oldest month), and the nearest-month fallback via `MonthJump`.
- `YearRail` model: tab list (newest first) and the mapping from a drag position (0…1 along the column) to (year, month bucket), with per-month and per-year boundaries for haptics.
- `ZoomLevel` keeps `.years`, `.months`, `.days` and their raw values. Add the pinch rule as a pure function (for example `ZoomStep.after(pinchOut:at:)` returning `.level(_)` or `.jumpList`): Days ↔ Months ↔ Years ↔ jump list, both ways; pinching in on the jump list returns to Years.
- Tests for all of it.

### Task 2 — The mosaic grid
- New row kinds in `GridRows.swift`: `mosaicHeader` (huge month word, parallax, year/count line, first-month hint) and `heroBlock` (hero + 4 tiles beside it, side by month), used at Months; the Years header gets the same huge thin type (tap → jump list); Days keeps its rows. Placeholder rows for unloaded months keep the same heights.
- `MosaicHeroTile` view with the crossfade rules above; the grid owns one timer that advances only the visible heroes.
- Header as described; remove `ZoomLevelPicker` from All photos (iPad Home's `PadHome` may keep its Years · Months · Days picker). Tapping a month or year word, or pinching out at Years, calls an `onOpenJumpList` hook (Task 3 fills it; until then it can be a no-op).
- Pinch: Days ↔ Months ↔ Years both ways, anchored as today; pinching out at Years opens the jump list.
- Bottom dial: remove the zoom-level mode from `DialBar` (`ZoomDialPhase`, its tests and `Router.libraryScrolling` if nothing else uses it). Library always shows the sections. Update spec §4 and §5.8 in `docs/v1-spec.md` for the new zoom and bar rules.
- Keep the right-edge scrubber working for now (Task 4 replaces it). Trash and iPad keep working.

### Task 3 — Jump list + month colors
- `MonthPaletteStore` wired to `Session`: computes from `LibraryIndex` assets off the main thread, disk-cached, published per month.
- `JumpListView` overlay as described (opens from a month or year word or a pinch out at Years; closes with Done, a pinch in (back to Years) or a jump; tap and row-drag to jump; quick chips; VoiceOver adjustable rows; Reduce Motion).
- Landing uses the existing month-request path and keeps the Months level.

### Task 4 — Left-edge year tabs, then finish
- `YearRailView` as described, replacing `TimelineScrubber` in All photos (Trash may keep the old scrubber). Appears on scroll and on a swipe in from the leading edge (a 20 pt edge zone; make sure it doesn't fight drag-to-select), fades ~1.5 s after the last touch/scroll.
- Spec §5.8 updated to the final behavior; code notes current.
- Final: full test run, then build the Debug app and **install it on the owner's phone (install only, don't launch)**. If the phone isn't available, say so.

## Status
- Task 1: done (e3dbe95), reviewed. Pure rules + 160 tests passing; the UI is untouched. Note for Task 3: `MonthPaletteCache.resolve` drops cached entries for months not in its input, so always pass every month.
- Task 2: done (1fe1e4a). Mosaic grid, hero tiles, header, pinch via `ZoomStep`, dial zoom mode removed. 166 tests passing. `onOpenJumpList` is a no-op hook in `AllPhotosView.openJumpList` for Task 3. On iPad the hero block has `(columns−2)×2` tiles beside it (12 at 8 columns) so no gap is left; `ZoomDial` code note is now a pointer stub. Reviewed: 166 tests pass; hero timer is one 3 s task, no per-frame redraws, layout work stays on the cached bucket path.
- Task 3: done (60286be). `JumpListView` overlay + `MonthPaletteStore` (disk-cached, off-main, published per month key). 175 tests passing. Colors come from the timeline buckets the `LibraryIndex` load fills (same data). `TimelineGrid.onOpenJumpList` now receives the top bucket id so the list can ring the month the grid was showing. Code note: `Features/JumpListView.md`. Reviewed: 175 tests pass; palette work runs off main, collapsed reruns. Fixed in 8ddc985: the list closed on a fingers-together pinch (the opening gesture); it now closes on a spread.
- Task 4: done (ab9afb8). `YearRailView` replaces the scrubber in All photos (Trash keeps `TimelineScrubber`). 176 tests passing. Added `YearRail.adjacent` (VoiceOver) and `Haptics.firm`. Unclear in plan: a swipe from the edge only reveals the tabs; the user lifts and touches the tabs to use them. Reviewed: 176 tests pass; tab column is Equatable (a drag or scroll doesn't redraw it), counts rebuild per timeline revision only. Fixed in 4198d3e: a system-cancelled edge swipe or rail touch left the tabs stuck showing (and heroes paused); both now use `@GestureState`. Installed on the phone after 4198d3e.
- After owner test (2026-12-21, 7445942): year tabs removed at the owner's call (25 years squeezed into ~20 pt tabs, unlike mockup B's 54 pt tabs); the mosaic has no scrubber, the jump list replaces it. Pinch stutter: live scale moved to `PinchZoom` so pinch frames don't re-run the grid body. Jump list couldn't scroll: the per-row `DragGesture` took vertical drags; replaced with `SidewaysPan`. 170 tests pass; installed.
- Owner test round 2 (a22a1bc): pinch still jumpy in a screen recording: the new level started at 0.6x (a small card) after the old grew to 2.4x, and the old scroll position flashed for a frame. Fixed with `PinchCurve` handoff + hidden-until-anchored. Installed. Owner asked to discuss a right-edge fast-scroll bar for the mosaic.
- 307ae38: owner asked for a right-edge scroll bar showing month and year; the old `TimelineScrubber` is back on All photos (lens = month + year at every level). Installed. Next: a UICollectionView prototype of an Apple-Photos-style live pinch (owner approved).
- 8353533: scrubber shows only while scrolling or scrubbing (owner request). Installed.
- 98e9622: jump list lists only years with photos. ed8b629: month words never drift off the leading edge; small months' heroes lead. Both installed.
