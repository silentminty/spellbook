# Pinch prototype: a UIKit grid with a live, Apple-Photos-style pinch

## Why

The owner finds Apple Photos' pinch "really, really nice" and ours "not there". Ours can't get there by tuning: `TimelineGrid` (SwiftUI `LazyVStack`) scales a picture of the old grid while the fingers move, then swaps in the new level on release. Apple's grid is live: every photo travels from its place in the old grid to its place in the new one while the fingers move, and the photo under the fingers stays under them. The owner can stop halfway or reverse.

UIKit's `UICollectionView` has this built in: `startInteractiveTransition(to:)` returns a `UICollectionViewTransitionLayout` whose `transitionProgress` the pinch drives. It reuses cells, so 30k–100k photos are fine. This prototype answers one question before any rewrite: **does a collection-view grid with a live, continuous pinch feel like Apple's on the owner's phone?** Nothing else.

The owner asked for the pinch to be **continuous**: one pinch, without lifting the fingers, flows from Days through Months to Years (and back), with no jumps between levels.

## Scope (one task)

Build a debug-only prototype screen, reachable on the owner's Debug build, that shows the library in a `UICollectionView` with a live pinch between Years, Months and Days.

### Entry point (Debug builds only)
- `#if DEBUG` toggle in `SettingsView` (`immich-native/Features/Settings/SettingsView.swift`): "Pinch prototype", stored with `@AppStorage("debug.pinchPrototype")`.
- `AllPhotosView` (`immich-native/Features/AllPhotos/AllPhotosView.swift`): in Debug, when the toggle is on, show the prototype instead of `TimelineGrid`, with the same header/bottom insets. Everything else (Trash, iPad Home, Release builds) is untouched.
- Put the prototype in new files under `immich-native/Features/AllPhotos/` (for example `PinchGridPrototype.swift`), wrapped in `#if DEBUG`.

### Data
- `session.timeline` (`TimelineStore`): one collection-view section per bucket (month), item count = `bucket.count`. Sections and items must be **the same at all three levels** (transition layouts need that), so Days also uses month sections for now.
- Unloaded months: placeholder cells (thumbhash if the asset is known, else a faint neutral) and `store.ensureLoaded(bucket)` from `cellForItemAt` / `prefetchItemsAt` (debounce like `TimelineGrid` does). When `store.revision` changes, reload only the sections that changed, and **never during an interactive transition** (defer to its end).
- Thumbnails: `session.pipeline.image(id, .thumbnail, maxPixel:)` in a task per cell, cancelled on reuse. Years can use the small `maxPixel` (`ZoomLevel.thumbnailMaxPixel`). Look at `AssetTile.swift` for the placeholder → thumbnail pattern.

### Layouts
- Three `UICollectionViewFlowLayout` instances with fixed square `itemSize` (columns from `ZoomLevel.columns(regular:)`: 14 / 4 / 3 on iPhone, spacing from `ZoomLevel.spacing`). Section header: the month and year in the app's type (small for Years, larger for Months/Days); header sizes can differ per layout, since the transition interpolates them.
- Fixed item sizes, not compositional or self-sizing, so 100k items lay out fast.

### The pinch (the whole point)
- A `UIPinchGestureRecognizer` on the collection view.
- Began/first change: the direction picks the target level (fingers apart = zoom in = fewer columns; together = zoom out). Pinching out at Years or in at Days does nothing in the prototype. Call `startInteractiveTransition(to: targetLayout)`.
- Changed: progress from scale, using the tile-size ratio `r = oldColumns / newColumns` (tile growth when zooming in): progress = `(scale − 1) / (r − 1)` zooming in, `(1 − scale) / (1 − r)` zooming out, clamped 0…1.
- **Anchor:** the photo under the pinch center at the start must stay under the fingers. After each progress update, read that item's interpolated frame from the transition layout and set `contentOffset` so it sits under the current pinch location (clamped to the content bounds). At the end, make the final layout land at the same offset (for example a `targetContentOffset(forProposedContentOffset:)` override on a flow-layout subclass that knows the anchor).
- **Continuous across levels:** when progress reaches 1 while the fingers keep going, finish that transition and start the next one in the same gesture, rebasing the scale (divide by the scale at the hand-over) so the motion doesn't jump. Reversing direction mid-gesture goes back the same way. Finishing and starting must not cause a visible hitch; if `finishInteractiveTransition` animates, drive the hand-over so it doesn't (for example only hand over at progress 1, when the transition layout already matches the target).
- **Steps:** use more column counts than the three levels so each step is small and the zoom reads as one motion. iPhone: 3 → 4 → 5 → 7 → 10 → 14 (Days = 3, Months = 4, Years = 14; the in-between counts are extra stops). iPad: 6 → 8 → 12 → 18 → 24. Make the list one constant so it's easy to tune. Headers follow the nearest level (day-ish detail at 3, month at 4–7, year at 10+). The stored level (`allPhotos.level`) is set from where the pinch ends.
- Ended: `finishInteractiveTransition()` if progress > 0.5 or the pinch velocity points the same way, else `cancelInteractiveTransition()`.
- Reduce Motion: no interactive transition; switch layouts without animation when the pinch passes the threshold.
- Light haptic (`Haptics.tap()`) when a level change completes.
- Tap on a photo: `router.openViewer(asset, in: store.loadedAssets, followsTimeline: true)` if that's a one-liner; otherwise skip it.

### Out of scope
Selection, drag-to-select, mosaic heroes and month words, jump list, scrubber, Viewer zoom transition, iPad polish, VoiceOver beyond labeled cells. Don't change `TimelineGrid`.

## Rules
- Build: the build command in the README. Tests: `xcodebuild test` on "SpellBook iPhone 17 Pro (27.2)". Test only on the simulator with `Tools/MockServer` (try `MOCK_ASSETS=100000` to check that scrolling and pinching don't hitch). No simulator screenshots or visual checks.
- Nothing O(library) per pinch or scroll frame: the gesture handler only sets progress and one content offset.
- Commit on `v1` (messages for outside contributors; no private paths, names or device ids).
- Install the Debug build on the owner's phone (install only, don't launch). If the phone isn't available, say so.
- Code notes: add a short note for the prototype under `Features/` (unique name, for example `PinchGridPrototype`), link it from `_Index.md`, `verified` = your commit.

## Report
Commit hash, test result, install result, and an honest list of what you expect to feel rough (anchor drift, header jumps, cell reloads), so the owner knows what to try.

## Status
- Prototype: built and installed on the owner's phone (commit 64b06a8). Awaiting the owner's feel test. Code note: PinchGridPrototype.
- Reviewed 2026-12-21: DEBUG-only, TimelineGrid/Trash/iPad Home untouched, gesture does O(1) work per frame (progress + one offset), hand-over at progress 1 with retry on the next runloop turn as planned. 172 tests pass. No changes needed.
