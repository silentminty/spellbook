# Plan: By heart

Builds what `docs/spells/by-heart.md` describes; that document is the source of truth. Do **one task per session**, in
order. Each task ends with: build check, all unit tests, commit on `v1`, report, stop. Test on the simulator with
`Tools/MockServer` only (every 13th mock photo is a favorite).

## Status

All four tasks done. Task 1: rules in `Derive/ByHeart.swift`, store in `Data/ByHeartStore.swift`. Task 2: the page in
`Features/Home/Spells/ByHeartView.swift`, its measurements, timing and swipe rules in `Derive/ByHeartPage.swift`, and
`Route.byHeart(opening:)` (`.arrival` from every Home layout; the Bento tile passes `.standingStill`). Task 3: `Route.allFavorites`,
`Features/Home/Spells/AllFavoritesView.swift` (the shared section grid, one section per year, regrouped off the main thread on
`store.revision`), the heading line and the Timeline day in `ByHeart`, and the page's "All 312 favorites" button (it gives up
"All", and its text stops growing at the largest regular size, so a big number fits between the orbs). `-debugRoute allfavorites`
opens the page directly. Task 4: the Bento tile in `Features/Home/Spells/ByHeartCard.swift` (`ByHeartSpellCard` keeps the stand-in art for the Book), its constants and spread math in `ByHeartMotion` (`tile…`, `reach`), `Router.showsByHeart`, and `RootView` owing the tile an arrival on each return from the background unless the page is open.

## Where things are

- The stand-in: `SpellID.silver` in `Derive/Spells.swift`; its words in `Derive/SpellLore.swift` and
  `Features/Home/Spells/SpellSubtitle.swift`; its art in `Features/Home/Spells/StandInSpellCard.swift`; its lack of a tap in
  `SpellCaster.casts`.
- The closest model is Spin: `Data/SpinStore.swift` (a store owned by `Session` that page and tile share),
  `Session.observeSpinLibrary` (library, removals and favorites), `SpinView.swift` (page, bottom bar, late images, face-centered
  crop), `SpinCard.swift` (tile, `tileOpening`, visibility and scene phase checks) and `RootView.swift` (background, route).
- `AssetActions.favoriteOverrides` holds hearts changed in this session, and `removedIDs` the removed photos.
- Crop: `SpinProjector.fillRect` and `FaceAligner.largestFace`. Colors: `SpellPalette` and `MonthColors` read thumbhashes.
- Grid by section: `PhotoSectionGrid`, `PhotoSectionMosaic`, `PhotoMosaic` and `PhotoSectionJumpRow`, as used by
  `YearsAgoTodayView.swift`.
- Orbs: `BackOrb` and `TimelineOrb` in `App/DialBar.swift`; `Route` and `BackTarget` in `App/Router.swift`. Sharing:
  `ShareHelper`, as the Viewer uses it.

## Tasks

### Task 1: The name, the rules and the store
- Pure rules in `Derive/ByHeart.swift`: the favorites of a library (with overrides and removals), newest first; the next
  favorite from what was shown when; grouping by year. The random generator is passed in, so tests can repeat it.
- A store owned by `Session`, shared by page and tile: the current favorite, the next one with its photo loaded, the way
  forward and back, the count, and whether the tile still owes its arrival since the app was opened. What was shown is saved
  on the device per server, never synced. Sort the library once per change, off the main thread; it has to stay smooth with
  100,000 assets, all of them favorites.
- Name, blurb ("The photos you gave a heart, one at a time."), subtitle ("The photos you gave a heart") and availability (5
  favorites). `silver` stays the raw value. Bento, Book, Sky and Reading keep the stand-in art, and there is still no tap.
- Tests for each rule: never shown first, then shown longest ago, back and forward again, a heart taken away from the
  current, next and past ones, fewer than 5, none, and an unknown saved history.

### Task 2: The page
- `Route.byHeart` with its back target, opened by `SpellCaster` from every Home layout. The spell now casts: it is a button,
  and VoiceOver stops saying "coming soon".
- Frame, photo, heart, date, bottom bar, share, Viewer, All photos on that day, Reduce Motion, VoiceOver, iPad.
- The arrival's timing and the swipe's decision (settle, next, back) are pure functions with tests. Animate the spreading
  color with one animatable value and a radial-gradient mask; don't rebuild the page on every frame.
- Until Task 3, the middle button isn't shown.

**Measurements from the mockup.** The mask is a circle centered at half the photo's width and 106% of its height. At progress
`c` (0 to 1) its radius is `720 × c`, solid up to `radius − 150` and clear at `radius`; scale these with the frame. The grey
photo has no saturation, 62% brightness and 90% contrast. Grey frame: `#8A9098` to `#4B5058`, diagonal; it fades out by `c` =
0.6. The heart is `#8A9098`, then `#FF5D73`, and beats over the first 35% of `c` (a half sine to 1.38×). Sliding photos sit 400
pt apart and tilt by 0.012° per point.

### Task 3: All favorites
- `Route.allFavorites` with its back target, pushed by the page's middle button ("All 312 favorites"). Years in the shared
  section grid, the jump list, the Viewer over all favorites, select, share and delete.
- It keeps up with hearts and removals, and loads off the main thread. Tests for the heading line and the sections.

### Task 4: The Home tile
- The Bento tile at its three sizes, showing the store's current favorite, with the arrival on each app opening. The Book
  keeps its stand-in art.
- The mask starts at the title block's heart: measure where it is instead of fixing numbers. The soft edge is 110 pt wide, and
  at full color no mask is left. Grey photo: no saturation, 66% brightness, 95% contrast.
- Remove what nothing uses any more. Update the Silver row and the sentences about stand-ins in `docs/v1-spec.md` §5.2,
  and this plan's status.
