# Move All photos onto the collection-view grid

## Why

The P1 pinch (docs/pinch-glass-plan.md) works because the debug prototype (`PinchGridPrototype.swift`) is a `UICollectionView` grid: it can place the next level exactly under the fingers before showing it, keep that level ready while hidden, and scale and fade both levels each frame without re-layout. The SwiftUI `TimelineGrid` can't do those reliably (a `LazyVStack` estimates unrendered row heights, so anchoring drifts). On 2026-12-21 the owner chose to keep the collection-view grid and bring the current grid's look into it, rather than port the pinch back.

## Where it ends

All photos (iPhone, and the iPad All photos screen) uses the collection-view grid in every build. `TimelineGrid` stays for Trash and iPad Home. Pinch: Days ↔ Months ↔ Years, stopping at both ends (no jump list on pinch, no frost, never a level bar). The month pill shows while pinching. Current state of the prototype: baadcd7 (continuous Years sections, month pill).

## Tasks (one handoff each, in order)

### Task 1: Scrubber on the new grid
- Put the existing `TimelineScrubber` over the prototype grid: right edge, shown only while scrolling or scrubbing and fading 1.5 s later, always on with VoiceOver, hidden during a pinch (same rules as `TimelineGrid`).
- `currentBucketID` = the month at the top of the current view (for Years, map the top item through `monthPath`). Update it from `scrollViewDidScroll` at most once per frame, and only when the month changes. Nothing O(library) per frame.
- `onScrub(bucket, fraction)`: scroll the current view to that month at that fraction (Years: the item offset inside the year section, from `offsetInYear`), without animation, and ask for the month to load.
- Lens: at Years it shows only the year ("2024"); at Days and Months it shows month + year as now. Add a parameter to `TimelineScrubber` (default keeps today's behavior, so Trash and `TimelineGrid` don't change).
- Stays `#if DEBUG` behind the "Pinch prototype" toggle like the rest of the prototype.

### Task 2: The mosaic on Months
- A custom `UICollectionViewLayout` for Months only: per month the huge thin month word header (newest month bigger, count line, parallax drift), a 2×2 hero block with tiles beside it (`MosaicHero.picks`, `heroLeading`), then plain tile rows. Rules as in `GridLayout.build(…, mosaic: true)`.
- Geometry: per-month layout cached by bucket version; item frames computed arithmetically; `layoutAttributesForElements(in:)` binary-searches month origins. Nothing O(library) per frame.
- The hero's first pick leaves the flow, so Months item indices differ from Days/Years: extend `monthPath`/`levelPath` so the pinch anchor maps correctly through a hero.
- Hero crossfade: one timer, the ≤2 heroes nearest the center, every 3 s, 0.8 s crossfade; off while scrolling, scrubbing or pinching, with Reduce Motion, or when the app is inactive (`HeroClock` rules).
- Headers and heroes may host the existing SwiftUI views (`MosaicWordHeader`, `MosaicHeroTile`) via `UIHostingConfiguration` if scrolling stays smooth at 100k; tiles stay UIKit cells.
- Tapping a month word opens the jump list (`onOpenJumpList`).

### Task 3: Tiles and selection
- Tile parity with `AssetTile`: badges, corner radius per level, thumbhash → thumbnail, viewer zoom-transition source, VoiceOver labels, iPad hover.
- Select mode (the header's Select pill): tap toggles, drag-select, select all per month (Days/Months) or year (Years) header, the existing selection bar actions.
- Long press menu as today; Space to preview on iPad; Library tab re-tap scrolls to top (`Router.allPhotosTopRequest`).

### Task 4: Switch over
- All photos uses the new grid in all builds; remove the debug toggle. Rename `PinchGridPrototype` to a non-prototype name and split the file if it helps. Keep `TimelineGrid` for Trash and iPad Home; remove only code that nothing uses anymore.
- iPad columns (6 / 8 / 24) checked; perf checked at `MOCK_ASSETS=100000`.
- Code notes: `AllPhotos`, `PinchGridPrototype` (rename), `MosaicRules`.

### Round 2 (owner test of 2700c06, 2026-12-21)

#### Task 5: Years
- No selection at Years: no checkmarks, taps open the viewer, long press does nothing, no Select all pill on year headers. Selecting and pinching to Years keeps the selection (it shows again when you pinch back in).
- Year headers use the same huge thin word as the month words (`MosaicMonthHeader` look: size, weight, count line, parallax), and tapping a year word opens the jump list (`onOpenJumpList`, at the year's first month or the top month).
- Scrubbing at Years is still slow on the phone after 6fc3dfc. Profile on the simulator at `MOCK_ASSETS=100000` (Instruments Time Profiler / os_signpost around `scrub(to:)` and cell configuration), find the cause, fix it. Likely suspects: every scrub jump replaces all ~400+ visible 14-across cells (heavy cell setup: badges, selection overlay, layers, thumbnail requests), and Years scroll frames already miss (22–26 ms) in Task 4's measurement. Ideas: a lightweight Years cell (one image layer, no badges/overlays now that Years has no selection), coalesce scrub jumps to one per display frame, skip thumbnail requests for cells passed over mid-scrub. Report before/after numbers.

#### Task 6: A 5-across mosaic, and Done only while selecting
- New level between Months and Years: the Months mosaic at 5 across (iPad 10): big month word, 2×2 hero with tiles beside it, plain rows. Pinch order Days 3 → Months 4 → 5 → Years 14 (iPad 6 → 8 → 10 → 24). Add the case to `ZoomLevel` without changing the stored raw values of existing levels; Trash and iPad Home (`TimelineGrid`) keep their levels. The month pill, scrubber, heroes (one timer), anchoring and month mapping work on it as on Months.
- Days pill: when a pinch lands on or passes through Days, the glass pill at the top shows the date of the photo under the fingers (e.g. "December 21, 2026", `LocalClock`), not just the month; other levels keep month + year.
- The header's Select pill goes away at rest; long press starts selecting, and a Done pill shows in the same spot only while selecting. VoiceOver gets a "Select" custom action on photos (so select mode stays reachable).

## Rules (every task)
- Build as in the README; `xcodebuild test` on "SpellBook iPhone 17 Pro (27.2)". Simulator + `Tools/MockServer` only; no simulator screenshots.
- Nothing O(library) per scroll or pinch frame.
- Commit on `v1` (messages for outside contributors; no private paths, names or device ids).
- Update the affected code notes (`verified` = your commit).
- Install the Debug build on the owner's phone (install only, don't launch); if the phone isn't available, say so.
- Report: commit hash, test count and result, install result, and an honest list of what may feel rough.

## Status
- Plan written 2026-12-21.
- Task 1 done (f144ca4): scrubber on the prototype grid.
- Task 1 reviewed: e8cd53c (year-only lens ticks once per year). 172 tests pass; installed. Awaiting owner test before Task 2.
- Owner (2026-12-21): run Tasks 2–4 back to back; owner tests at the end. Task 2 handed off.
- Owner report (2026-12-21, on e8cd53c): two scrubbers, and scrubbing at Years is slow. Diagnosis: (a) the collection views still show UIKit's vertical scroll indicator, which becomes draggable on long content (TimelineGrid hides its indicator); (b) at Years each month that finishes loading reloads its whole year section (`applySnapshot` maps changed months to year sections and calls `reloadSections`), so every visible Years cell is rebuilt for each loaded month while scrubbing. Fix during the Task 2 review, before Task 3: `showsVerticalScrollIndicator = false` on every level; on store changes with unchanged counts, reconfigure only the visible items of changed months (`reconfigureItems`) instead of reloading sections; reload sections only when a count changed.
- Task 2 done (b4d1b70): mosaic layout on Months in the prototype (`PinchMosaic.swift`), heroes on one timer, month word opens the jump list. 182 tests pass; installed. Awaiting Tasks 3–4 before the owner tests.
- Task 2 reviewed (2026-12-21): 6fc3dfc adds the owner-report fix (scroll indicator hidden on every level; same-size month loads reconfigure visible cells instead of reloading sections). 182 tests pass; installed. Task 3 handed off.
- Task 3 done (e6d66b4): tile parity, select mode (tap, drag, per-header Select all), long press, Space / ⌘A, pointer lift, zoom-transition source, inspector, Library re-tap scroll to top, on the prototype grid. 190 tests pass; installed. Awaiting Task 4.
- Task 3 reviewed (2026-12-21): cca261b adds Esc to end select mode (the controller holds keyboard focus, so AllPhotosView's Esc handler didn't get the key). 190 tests pass; installed. Task 4 handed off.
- Task 4 done (2700c06): All photos uses the collection-view grid in every build (`LibraryGrid*`, `LibraryMosaic`, `LibraryTiles`); debug toggle and DEBUG gates removed; the SwiftUI mosaic mode in `TimelineGrid` / `GridLayout` removed (Trash and iPad Home unchanged). 182 tests pass; Release simulator build passes; installed. Plan complete, awaiting the owner's test.
- Task 4 reviewed (2026-12-21): no changes. Release builds, 182 tests pass, installed. Plan complete; awaiting the owner's test.
- Round 2 (2026-12-21): owner asked for no selection at Years, year words like month words and tappable, faster Years scrub, a 5-across step, and no Select pill at rest (Done while selecting). Owner picked: Done only while selecting; mosaic at 5; keep selection hidden at Years. Tasks 5–6 added; Task 5 handed off.
- Owner (2026-12-21): at Days the pinch pill should show the date. Added to Task 6 (Task 5 was already handed off).
- Task 5 done (f5fe8c4): no selection at Years (selection kept for the other levels), year headers are month-style words that open the jump list, Years scrubbing/scrolling fixed (cause: a corner mask per tile plus a heavy cell; now a one-layer cell with pre-rounded photos, photos fetched after the scrubber is released). Simulator at 100k: scrub jumps 49–68 ms → 18 ms mean frame gap, 5,000 pt/s fling 27 → 16.7 ms. 183 tests pass; installed. Task 6 not started.
- Task 5 reviewed (2026-12-21): 4289995 (Years cell calls super on reuse). 183 tests pass; installed. Task 6 handed off.
- Owner (2026-12-21): in the jump list, tapping a year should jump to it. Done in 67dae05 (year label jumps to the year's newest month); not yet built or installed (Task 6 was mid-edit in the tree), so the Task 6 review builds, tests and installs it too.
- Owner (2026-12-21): the pinch pill doesn't show at Years. Cause: `show(level:)` and the pinch end call `view.bringSubviewToFront(cv)`, which puts the level's collection view above the pill (added once at setup); Months' see-through header area lets it show, Years' dense tiles cover it. Fix in the Task 6 review (the controller was mid-edit): keep the pill above the grids (insert grids below the pill, or bring the pill to front after each switch).
- Task 6 done (9bd6101): 5-across Months level (`ZoomLevel.months5`, raw value 3; pinch Days → Months → 5 → Years), date in the Days pinch pill, no Select pill at rest (Done while selecting; long press and a VoiceOver "Select" action start it). 186 tests pass; installed.
- Task 6 reviewed (2026-12-21): code as planned (raw values kept, TimelineGrid levels unchanged, mosaic state per level, heroes on one timer). be27021: grids are raised to just below the pinch pill (`raiseGrid`) instead of to the front, for the owner's "no pill at Years" report. The pill already had `zPosition` 1, so the cause isn't confirmed (likely the glass effect following subview order); owner to check on the phone. 186 tests pass; installed with 67dae05 (jump-list year tap). Round 2 complete; awaiting the owner's test.
- Owner round (2026-12-21): 4cae34f the Years scrubber lands on the top of a year (newest month), like the jump list's year tap. 4e71278: no "Library · count" header bar (grid and scrubber take the full height; Done floats over the grid's top right while selecting); Years tiles show the photo's average color (thumbhash header) while scrubbing; long press 0.5 s and not while scrolling or pinching. 187 tests pass; installed. Owner: this finishes the All photos page.
