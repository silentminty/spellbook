# Plan: Live portraits

Approved 2026-12-22. Builds what `docs/spells/live-portraits.md` describes; that document is the source of truth.
Do **one task per session**, in order. Each task ends with: build check, unit tests where the sandbox allows, commit
on `v1` (only its own files and hunks), report, stop. Test on the simulator with `Tools/MockServer` only; no
simulator screenshots or visual checks: the owner tests on the devices.

## Where things are today

- Spell id `SpellID.livePortraits` in `immich-native/Derive/Spells.swift` (availability, `Spells.livePortraits`,
  `Spells.portraitSize`). Deck data `SpellDeckData.liveAssets` (every Live Photo, newest first) in
  `Features/Home/Spells/SpellDeck.swift`. Card `Features/Home/Spells/LivePortraitsCard.swift` (wall of 4/3/2 frames,
  one shared `VideoController`, plays while ≥ 40% visible). Tap in `Features/Home/Spells/SpellCaster.swift`
  (`router.openViewer(data.liveAssets, at: 0)`). Lore in `Derive/SpellLore.swift`, subtitle in
  `Features/Home/Spells/SpellSubtitle.swift`. Day rotation: `SpellBento.dayNumber` (`Derive/SpellBento.swift`).
- Book / Sky / Reading draw the `.large` card with `\.spellBookArt` set (`SpellBookView.swift`); Arrange draws
  `SpellPreviewArt` (`SpellArrange.swift`).
- People: `Data/PeopleStore.swift` (`named`, `assets(for:)`). Faces: `Features/People/` (`PeoplePortraitImage`).
- Routes: `Route` and `BackTarget` in `App/Router.swift` (`.palette`, `.yearsAgoToday` are the spell-page
  examples), destinations in `App/RootView.swift` and `App/PadRootView.swift`, `router.openViewer`.
- Spell pages to copy the shape of: `Features/Home/Spells/YearsAgoTodayView.swift`, `PaletteView.swift` (back orb,
  thin display title `Tokens`/shared style, dark page).
- Video: `VideoController`, `VideoPlayerFactory.item(for:client:)`, `PlayerLayerView` (`Features/Viewer/VideoPlayerView.swift`),
  `session.client.videoURL(_:)`. Core Motion: a private shared `CMMotionManager` in
  `Features/Viewer/PhotoSphereView.swift` (`SphereMotion`).
- Viewer Live Photos: `ViewerView.badges(size:)` (`MediaBadge`), `livePlaying`, `handleLongPress`, and
  `LivePhotoOverlay` (hold to play, looping, with sound) in `VideoPlayerView.swift`.
- Preferences on the device: `SpellPreferences` (UserDefaults) in `Derive/Spells.swift`.

**Not ours:** the working tree has uncommitted edits by someone else in `README.md`, `App/Router.swift`,
`Features/AllPhotos/JumpListView.swift` and `immich-nativeTests/BackTargetTests.swift`. Never commit them. When a
task edits `Router.swift`, commit only its own hunks (`git add -p`), and leave the other hunks as they are.

## Tasks

### Task 1: Rules and data (pure logic + tests)
- New pure, `Sendable` file `Derive/LivePortraits.swift`:
  - **Wall layout** `LivePortraitWall.layout(assets:height:)` for assets newest first: bays (a tall single, or two
    stacked), frame rects sized with `Spells.portraitSize`, sizes and vertical offsets varied by a stable hash of
    the asset id (never `hashValue`, which changes per launch), a year plaque slot where the local year changes,
    which frames hang from the rail (top row), and the total width. Taller walls (iPad) fit three frames high
    where a bay allows. Must handle thousands of assets quickly (plain arithmetic, one pass).
  - **Front frame**: given the wall and a visible-center x, the frame nearest it; and the scroll offset that puts a
    given asset in front (for opening on the tile's portrait and for Step closer's swipes).
  - **Neighbors** in wall order (next / previous) and the year of each plaque with its x (for the Years list and
    VoiceOver's Next year / Previous year).
  - **Label**: "City · Jul 2024" or "Jul 2024"; Step closer's full date "Tuesday, July 14, 2024 · City"
    (`LocalClock`, American English, `en_US_POSIX`-safe formatting with the device locale for month names).
  - **Rooms**: `all`, `favorites`, `person(id, assets)`, filtered from the Live Photo list, newest first, trashed
    never; `favorites` is unavailable when empty.
  - **Today's portrait** `todaysPortrait(liveAssets:today:)`: favorite Live Photos rotated by
    `SpellBento.dayNumber`; none → the same rotation over the newest 30; nil when there are no Live Photos.
- **Live playback preference** (`Derive` or `Data`): a small UserDefaults-backed store, default on, key
  `viewer.livePlayback`; injectable `UserDefaults` for tests.
- `SpellLore.blurb(.livePortraits)` → "Your Live Photos on a wall. The one in front of you wakes." (update its test).
- Unit tests for every rule: bay packing and no overlaps, stable layout across runs, plaques at year changes,
  front-frame choice and offsets, neighbors at the ends, labels with and without a city, rooms (trashed excluded,
  empty favorites), today's portrait (favorites rotation, fallback, empty), the preference default and saving.
- No UI changes yet.

### Task 2: The gallery wall page
- New route `Route.livePortraits(assetId: String?)` with its `BackTarget` (spell emblem and title), destinations
  on iPhone and iPad. Card tap and the Book / Sky / Reading / Arrange casts push it from Home
  (`assetId` = today's portrait from the tile, nil from the other casts) instead of opening the Viewer.
- New `Features/Home/Spells/LivePortraitsView.swift` (+ small files as needed): look, hang, rail and wires, year
  plaques, museum labels, waking (one shared `VideoController`, muted, plays once after the scroll rests ~0.4 s,
  spotlight + glow + LIVE badge, others dimmed), subtitle, opening on a portrait, iPad, Reduce Motion and
  VoiceOver, all as in the spell document. Draw only frames near the visible range (read the scroll position
  with `onScrollGeometryChange` / `onScrollPhaseChange`); thumbnails via `AssetImage`.
- Rooms: **All** and **Favorites** pills and the **Years** list in this task. Show the **People** pill but leave it
  disabled until Task 3.
- Tapping a frame opens the Viewer over the current room's list on that photo for now (Task 3 puts Step closer in
  between).

### Task 3: Step closer + the People room
- `Features/Home/Spells/LivePortraitsStepCloser.swift`: everything in "Tap a portrait: Step closer" (matched
  move out of the wall and back, dimmed and blurred wall, full-date label, arrival play once muted, touch and hold
  with sound, swipes along the wall with the wall scrolling behind, Open → Viewer over the room's list, close by
  back orb / swipe down / tap outside, Reduce Motion, VoiceOver actions). One call site in the wall view, so the
  tap can later go straight to the Viewer by changing one line.
- People room: the pill shows the named-face row (`PeopleStore.named`, faces with `PeoplePortraitImage` or the
  existing face thumbnail view); no person picked → wall unchanged (newest first); pick one → load
  `PeopleStore.assets(for:)` off the main actor, keep Live Photos, rehang with the crossfade, subtitle
  "Maya · 214 portraits"; tap again → everyone; empty-person line.

### Task 4: Home tile: the lenticular plate (Bento)
- Move the shared `CMMotionManager` out of `PhotoSphereView.swift` into a small shared motion source that both the
  photo sphere and the tile can use without fighting over the device-motion handler (start when the first user
  starts, stop when the last stops).
- `LivePortraitsCard` (Bento only, i.e. when `\.spellBookArt` is false) draws the plate at the three sizes as in
  the spell document and mockup T4: gilt rim, ridges, sliding light band, rotation with tilt, ~20 decoded motion
  frames chosen by tilt (decode once with `AVAssetImageGenerator` on an authorized asset like
  `VideoPlayerFactory` builds; show the photo until ready), idle self-rock after ~3 s still or with no sensor,
  tilt measured from a reference taken when the tile appears. Runs only ≥ 40% visible, scene active, Viewer
  closed, Reduce Motion off. Today's portrait from Task 1. Tap pushes `.livePortraits(assetId:)`.
- With `\.spellBookArt` (Book), Sky, Reading and Arrange keep today's wall art and behavior.

### Task 5: Viewer: Live on or off, remembered
- The LIVE badge becomes a button (44 pt touch area) that flips the Task 1 preference; icons and VoiceOver as in
  the spell document.
- When the preference is on (and Reduce Motion is off), landing on a Live Photo plays its motion once, muted,
  then settles; moving to another photo stops it. Touch and hold keeps today's behavior (with sound, looping) in
  both modes, and still yields to the face long-press. `LivePhotoOverlay` gains the play-once-muted mode.
- Step closer's arrival play follows the same preference.
- Tests for the preference wiring where it is pure (e.g. a small "should auto-play" helper).

## After each task (done by the reviewing session, not the builder)

Run the simulator tests, install on the owner's iPhone and iPad (install only, never launch), and update the vault
notes the task touched (`HomeScreen`, `Spells`, `Router`, `Viewer`, plus a new note for the Live portraits page).
