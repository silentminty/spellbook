# Pinch P1 "Glass depth": rework the debug pinch prototype

## Why

The first prototype (commit 64b06a8, `PinchGridPrototype.swift`) drove `UICollectionView.startInteractiveTransition(to:)`. On the owner's phone it looked broken: the grid drifted away from the fingers, tiles staggered and overlapped mid-step, the screen went blank for 1–2 s at hand-overs, and the grid landed somewhere else. Likely cause (not proven): the transition layout gathers its items for the content offset at the start, and moving `contentOffset` every frame to keep the anchor scrolls into areas it never prepared; each hand-over also waits for UIKit to tear the previous transition down.

The owner then chose a SpellBook-specific pinch instead of copying Apple's: **P1 Glass depth** (mockup: canvas artboard "P1 · Glass depth — the old grid frosts over", file `ApPinchGlass.dc.html`). Tiles never travel between grid positions. Each level is a pane of glass: while the fingers move, the current grid scales under the fingers and frosts over, and the next level's grid, already laid out and anchored, sharpens behind it.

## What P1 does (the spec)

One pinch, without lifting, goes Days (3 columns) → Months (4) → Years (14) → jump list, and back. Fingers together = zoom out.

For one step from level A to the next level B, with `t` = progress 0…1:
- **Tile size follows the fingers.** The apparent tile size is `S_A · (S_B / S_A)^t` (geometric). Pane A is drawn at scale `k_A = size / S_A`, pane B at `k_B = size / S_B`, both about the same point.
- **Anchor.** The photo under the pinch center at the start (in A) is also found in B's layout (same asset index). Both panes place that photo's center at the same screen point `P(t)`: `P.y` = the pinch location's y; `P.x` moves from the photo's column center in A (t = 0) to its column center in B (t = 1), so at rest each grid is aligned to the screen edges.
- **Pane A (outgoing, in front):** alpha `1 − smoothstep(t)`; a glass frost over it whose strength follows `t` (see Frost below); slight brighten.
- **Pane B (incoming, behind):** alpha `min(1, 1.15 · smoothstep(t))`; a little blur that clears as `t → 1` (optional, only if it's cheap; frost on A alone is enough).
- **Glint (optional):** a faint diagonal light band that sweeps across pane A once per step, opacity `sin(π t)`.
- **Hand-over:** at `t = 1`, B becomes the current pane (scale 1, no frost) and the next step starts in the same gesture, rebasing the scale so nothing jumps. Reversing mid-step runs `t` back toward 0. No layout transitions, no `finishInteractiveTransition`, nothing to tear down: a hand-over only swaps which view is "current" and re-anchors the next one.
- **Release:** animate `t` to 1 (finish) if `t > 0.5` or the pinch velocity points that way, else to 0, with a short ease-out (≈0.25 s). The settled level is stored in `allPhotos.level`. Light haptic (`Haptics.tap()`) when a level change completes.
- **Past Years:** pinching out at Years frosts the Years grid the same way; on release past the threshold, call the existing jump list opener (`AllPhotosView.openJumpList`, passed in like `TimelineGrid`'s `onOpenJumpList`, with the top month's bucket id). Picking a month in the jump list sets `router.allPhotosMonth`: the prototype scrolls its current grid to that month's section, in Months.
- **Reduce Motion:** no scaling or frost: when the pinch passes the threshold, crossfade (0.2 s) to the next level's grid, anchored on the same photo.

## How to build it (UIKit, in the existing debug prototype)

Rework `immich-native/Features/AllPhotos/PinchGridPrototype.swift` in place (same `#if DEBUG`, same Settings toggle "Pinch prototype", same entry in `AllPhotosView`). Keep its data source, cells, thumbnail loading, prefetching, store-change deferral and header code. Remove the transition-layout code (`startInteractiveTransition`, `finish/cancelInteractiveTransition`, the retry loop, `PinchAnchorState`'s use in `targetContentOffset`).

- **One collection view per level** (3 levels), each with its own fixed flow layout (Days 3, Months 4, Years 14 columns on iPhone; iPad 6 / 8 / 24 from `ZoomLevel.columns(regular:)` and spacing from `ZoomLevel.spacing`), stacked in one container, same data source. Only the current level's view is visible and scrollable at rest; the others are hidden (`isHidden = true`) until a pinch starts toward them. A hidden collection view does no layout work for scrolling.
- **Pinch began:** pick the anchor photo under the pinch center in the current view. Before showing the neighbor view B, set its `contentOffset` so the anchor photo's center lies at the pinch point (use `layoutAttributesForItem(at:)` of B's layout; call `layoutIfNeeded()` once), then unhide it behind A.
- **Pinch changed:** compute `t` from the rebased scale (same formula as before: `r = S_B / S_A`; `t = (s − 1) / (r − 1)` zooming in, `(1 − s) / (1 − r)` zooming out, clamped). Apply to each view only a `transform` (scale about `P`, as translate + scale) and `alpha`, plus the frost fraction. Don't change `contentOffset` during the pinch; the transforms carry the motion. This is O(1) per frame.
- **Frost:** a `UIVisualEffectView` (a light material, e.g. `.systemUltraThinMaterialLight` or `.systemThinMaterial`) over pane A, with its blur driven by a paused `UIViewPropertyAnimator` (`fractionComplete = t`). Reset/recreate the animator at each hand-over; stop it with `stopAnimation(true)` when the pinch ends (a paused animator left running breaks the effect view on backgrounding).
- **Hand-over at t = 1:** reset B's transform to identity and fold the transform's offset into B's `contentOffset` so B sits exactly where it appeared (no visible move); hide A and reset its transform and alpha; B becomes current. If the fingers keep going, prepare the next neighbor the same way.
- **Loading:** a neighbor view that unhides mid-pinch shows thumbhash/neutral placeholders for months not loaded yet; never reload sections during a pinch (defer as now).
- **Taps** open the viewer as now.

## Rules
- Only `PinchGridPrototype.swift` (and, if needed, the two-line wiring in `AllPhotosView` to pass `openJumpList` and honor `router.allPhotosMonth`). Don't change `TimelineGrid`, Trash, iPad Home or Release builds. Everything stays `#if DEBUG`.
- Build: the build command in the README. Tests: `xcodebuild test` on "SpellBook iPhone 17 Pro (27.2)". Simulator + `Tools/MockServer` only (try `MOCK_ASSETS=100000`). No simulator screenshots.
- Nothing O(library) per pinch or scroll frame.
- Commit on `v1` (message for outside contributors; no private paths, names or device ids).
- Update the code note `PinchGridPrototype` (what changed, `verified` = your commit).
- Install the Debug build on the owner's phone (install only, don't launch). If the phone isn't available, say so.

## Report
Commit hash, test result, install result, and an honest list of what may feel rough.

## Status
- P1 rework: built in ed467bf (build and tests pass, installed on the phone); awaiting owner verdict.
- Reviewed 2026-12-21: DEBUG-only, TimelineGrid/Trash/iPad untouched, no transition-layout code left, per-frame work is transforms/alpha/frost fraction, frost animator stopped at gesture end. One fix, 415c911 (Reduce Motion: lifting during the crossfade left no grid). 172 tests pass; reinstalled on the phone.
- Owner test 1 (2026-12-21): zoom feels good; the frost read as a grey film, and Years looked like Months. 2caa919: frost removed (scale + fade only), jump list taken out of the pinch (owner's call), Years gets one header per year like the main grid. Installed; awaiting retest.
