# Plan: Spin

Builds what `docs/spells/spin.md` describes; that document is the source of truth. Do **one task per session**, in
order. Each task ends with: build check, all unit tests, commit on `v1`, report, stop. Test on the simulator with
`Tools/MockServer` only.

## Status

Implemented. The shared store picks the day and photo, the projector page plays the spin, and the Bento tile shows the
current landing. The Book keeps its still reels, and casting Spin from any Home layout opens the page already spinning.

## Before the projector

- The card: `Features/Home/Spells/SpinCard.swift` (three reels, drawn by the Bento and the Book).
- The pick: `Spells.spinDay` and `Spells.SpinDay` in `Derive/Spells.swift`; `SpellDeckData.spinPreview` in
  `Features/Home/Spells/SpellDeck.swift`.
- The tap: `SpellCaster.cast(.spin)` and `openSpinDay` in `Features/Home/Spells/SpellCaster.swift`.
- Pages: `Route` and `BackTarget` in `App/Router.swift`; `BackOrb` and `TimelineOrb` in `App/DialBar.swift`;
  `Router.openAllPhotos(on:)`.
- To copy: `TripView.bottomBar` (bottom bar), the small tile of `LastTripCard` (full-tile photo with `SpellPhotoShade`),
  `titleStyle` (thin titles), `FaceAligner` (Vision off the main thread, `largestFace`).

## Tasks

### Task 1: Pick the day and the photo
- Pure rules in `Derive/`: days that qualify, the recent landings, the order in which limits are dropped, the photos to
  check, and choosing the photo from the check's results. The random generator is passed in, so tests can repeat it.
- The Vision check in its own file, off the main thread, on thumbnails from `ImagePipeline`. The label lists and
  thresholds sit together in one place. Pass the check in, so tests use a fake one: Vision's classifier may not run in the
  simulator, and a failure must count as "not paper, not preferred".
- A store owned by `Session` that the tile and the page share: the current day, the next one (picked, checked, photo
  loaded), and a way to spin. It keeps up with library changes and removed photos. Recent landings are saved on the device,
  separately for each server, and never synced.
- Group the library by day once per library change, off the main thread. It has to stay smooth with 100,000 assets.
- No visible change yet. Tests for each rule, small libraries, all-paper days, a failing check, and spinning before the
  next day is ready.

### Task 2: The projector page
- `Route.spin` with its back target, opened by `SpellCaster` for every Home layout. The page: wall, date, beam, tray,
  bottom bar, Viewer, All photos on that day.
- The tray as its own view, usable at any size, drawn in one pass (`Canvas`), and redrawn only while it moves. Its
  geometry and the spin's timing are pure functions with tests.
- The spin: button, tray swipe in both directions, haptics, Reduce Motion, VoiceOver, iPad. The swipe back from the
  screen's edge keeps working.
- Until Task 3, the old card's tap opens the page instead of spinning its reels.

**Measurements from the mockup.** The tray is drawn in a 390 × 300 box, then scaled (0.9 on the page, with the box's top
left corner at 19.5, 504 on a 390 × 844 screen):
- Tray: an ellipse centered at (195, 160), radii 186 × 82, `#25232D` with a `#4A4757` edge; the same ellipse 12 pt lower in
  `#0C0B11` for its thickness; the hole, radii 104 × 44, `#15131B` with a `#3A3746` edge. The year sits in the hole, 22 pt
  light.
- Slides: 56. Slide `i` stands at the angle `a = (i + 0.5 + turn) / 56 × 2π`. It is a quad from the inner ellipse
  (radii 116 × 50) to the outer one (176 × 77), both centered at (195, 158), and `30 + 6 × sin(a)` tall. Draw them back to front
  (by `sin(a)`), with a 1.6 pt `#F4EEE0` edge.
- The day's slide: a 58 × 50 `#F4EEE0` frame, radius 4, at x 166, with the photo inset by 8. Its top is at y 36 when raised
  and 62 when sunk; it is drawn behind the other slides, and glows warm when raised.
- Beam, in screen points: from (186, 544)–(204, 544) up to the photo's bottom corners, `#FFF3D6`, 70% at the slide fading to
  8% at the photo.
- One spin turns the tray by 73 slides, cubic ease-out. The photo's blur goes from 9 pt to 0 as the lamp comes on.

### Task 3: The Home tile
- The Bento tile at its three sizes, using Task 2's tray, showing the store's current day. One tap turns the lamp off and
  opens the page already spinning. Going back shows the page's day.
- The Book keeps its reels, standing still. Sky, Reading and Arrange don't change.
- Remove code nothing uses any more (`spinPreview`, the reel animation, the old pick) and its tests. Update the Spin row in
  `docs/v1-spec.md` §5.2 and this plan's status.
