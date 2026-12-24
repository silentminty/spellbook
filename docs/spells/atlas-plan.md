# Plan: Atlas

Builds what `docs/spells/atlas.md` describes; that document is the source of truth. Do **one task per session**, in order. Each
task ends with: build check, all unit tests, commit on `v1`, report, stop. Test on the simulator with `Tools/MockServer` only.

## Status

Task 1 is implemented. Atlas appears from the first located photo or video and keeps the saved `passport` ID. The Home
layouts use the existing art. `AtlasCamera` and `AtlasProjection` share the view from globe to map,
and `Atlas.Library` builds the nested light and round-photo groups. `Session.atlas` prepares the library and people filter
off the main actor and remembers the five most recent tile places per server on the device.

The camera centers stop at the Web Mercator latitude limit. The globe still includes polar photos. The 14- and 62-point
distances select cuts in the spherical hierarchy at the camera's center scale, using √2 zoom steps. Opening samples
evenly spaced directions against the coarse groups and favors the hemisphere containing the most photos in that sample.
The tile gives each eligible area of roughly 100 km equal weight. If every alternative is closer than 100 km, the tile
uses the farthest area. A lone area stays in place. Titles use the counts of the visible groups when the camera settles.

Task 2 adds the pushed Atlas page on iPhone and iPad. Every Home layout opens it. A UIKit scene draws the bundled coastlines,
lights and round photos, with a display link active during movement and splitting. It fades in the native map
across the whole page; a bottom layout margin lifts Apple's label above the orbs. The sky, the sea and the rim are painted once
and only move (`AtlasSpace`), the lights are one Metal draw call (`AtlasLightField`), and the coastline uses fewer points and
pixels while it moves. In a debug build on a simulator, the land takes 5 to 14 ms a frame and 2,000 lights about 1 ms. Only the
whole-earth button and settled heading update SwiftUI, and the All photos orb uses the newest visible day. VoiceOver can zoom
the earth, and iPad pointer scrolling zooms around the pointer.

Task 3 opens lights and round photos in a year grid and rings the selection. From space, only lights show.
Round photos fade in from 1.3× to 1.8×. The people capsule opens a ranked row of named faces with the shared With · Only
switch. The last result stays on the map until the next filter is ready. A failed pick is undone with a toast, and a filter
with no matches clears the lights.

Task 4 replaces the Bento art at all three sizes with the cropped earth and the full library's lights. The tile turns once
per opening when at least 40% is visible, and the selected light grows into a photo. It uses the shared sky, land, and glow
drawing, with cached glow sprites for the whole-earth cut and a display link only during the turn. The selected light
stays far enough inside the crop to open a full circle, including in the wide tile at southern latitudes. A lone area
shows its photo immediately. Reduce Motion crossfades to the settled view.

Task 4b pushes a year grid on iPhone and narrow iPad pages. It zooms from the tapped light and crossfades with Reduce
Motion. The grid has a Jump list and opens All photos on the newest day of the visible year. On iPad pages at least 800
points wide, a 400-point side panel leaves room for the map. Crossing that width closes the photos. The ring shows on the
first tap, and UIKit resolves single and double taps before opening photos. VoiceOver focuses the title and Escape
returns to the map. Both photo views follow the opened area across rebuilds and close when it has no matching photos.
The people filter stays active until Atlas leaves the stack.

Atlas opens and returns to the detected home, with the unfiltered library's opening center as a fallback. The Bento tile
turns from home when available and favors areas at least 1,000 km away within its existing history rules. With no detected
home, its turn starts at the earth already drawn on the tile. A tap on the tile opens Atlas at its destination with the
same tilt. Home is remembered per server on the device, never synced, so the earth stands there while the library loads.
Task 5 removes Places and Tip the map. The iPad sidebar offers Atlas when there is a located asset and lists up to five saved
trips by newest starting date. Atlas starts at home from the sidebar and restores its camera when returning to that section.
Its people filter is shared with any pushed Atlas page and clears after the last opening closes. One impossible day uses the
Trips library and saved trip rules for its labels.

## Decided technique

Apple's map can't be the globe: in the simulator it stays flat at any distance even with realistic elevation, and its colors
drown the lights. So there is **one camera of our own**, and every layer follows it:

- `AtlasCamera`: the center (latitude, longitude) and `scale`, in points per radian of arc at the center. The whole earth is
  `scale` 174; the closest is about 4,000,000 (25 m is then about 16 pt).
- **One projection** for land, lights and photos. Up to `scale` 1,500 it is orthographic (a globe). Between 1,500 and 4,000 it
  blends, point by point, into Mercator around the same center. From 4,000 it is exactly Mercator, with the same scale at the
  center: a world width of `2π × scale × cos(latitude)` points.
- **Backdrop:** the drawn land, and from 4,000 to 7,000 an `MKMapView` fading in over it. The map is flat (`elevationStyle:
  .flat`, `emphasisStyle: .muted`, no points of interest, dark), takes no touches except for its Legal link, and gets its visible
  map rect from our camera, so it lines up with the lights. A dark layer of about 35% lies between it and the lights.
- Gestures only change our camera.

Coastlines: `Tools/AtlasLand/land.json` (Natural Earth, public domain; the README there explains the format). Bundle it with
the app and decode it once, off the main thread, into unit vectors.

## Where things are

- The stand-in: `SpellID.passport` in `Derive/Spells.swift`; its words in `Derive/SpellLore.swift` and
  `Features/Home/Spells/SpellSubtitle.swift`; its art in `StandInSpellCard.swift` and `SpellArrange.swift`; its tap in
  `SpellCaster.swift`.
- The closest model for store, page and tile is By heart: `Data/ByHeartStore.swift`, `Session.observeSpinLibrary`,
  `ByHeartView.swift`, `ByHeartCard.swift` (`tileOpening`, visibility and scene phase), `Route.byHeart` and `RootView.swift`.
- Located photos: `LibraryIndex.geotagged`. `AssetActions.removedIDs` holds removed photos, `favoriteOverrides` changed hearts.
- People: `PeopleStore.named`, `timelineAssets(for:)` and `PersonTimeline.Together` (With and Only). The switch and the
  names: `withOnlySwitch` and `PeopleNames.joined` in `Features/People`. Faces: `PersonAvatar`.
- Grid by year: `PhotoSectionGrid`, `PhotoSectionHeader` and `PhotoSectionMosaic`, as `AllFavoritesView.swift` uses them.
- Orbs: `BackOrb` and `TimelineOrb` in `App/DialBar.swift`. Glass: `barGlass` and `Glass.swift`.
- The sidebar section and its recent trips are in `PadRootView.swift`. `Router.showsAtlas` covers both route and section
  openings. `TripStory.mapTripNames` supplies the trip labels in `ImpossibleDayView.swift`.

## Tasks

### Task 1: The name, the rules and the store
- Pure, tested rules in `Derive/`: the projection in both directions, with visibility on the globe's far side; the camera (drag,
  zoom around a point, limits, crossing the date line, the poles); the nested groups; which round photos show; the light under
  a finger; names, titles and counts; the sheet's years; the filter; the tile's next place.
- Groups: built bottom-up from spots, one level for each factor of √2 in scale, so every group has one parent. Use a spatial
  hash, not a comparison of all pairs. 100,000 photos in under a second in a release build, off the main thread and cancelable.
- A store owned by `Session`, shared by page and tile: the groups, the filter, the counts, and whether the tile still owes its
  turn since the app was opened. It follows the library, removals and hearts. The tile's last places are saved per server on
  the device, never synced.
- Name, blurb ("Everywhere you've taken photos, on one earth."), subtitle ("Everywhere you've taken photos"), emblem and
  availability. `passport` stays the raw value. All layouts keep the stand-in art, and the tap still opens Places.
- Tests also cover: both sides of the date line, no city, no country, two spots in one city splitting, the same groups after
  zooming in and out, an empty filter result, exactly one located photo, and none.

### Task 2: The page
- `Route.atlas` with its back target, opened from every Home layout instead of Places.
- Backdrop, lights, round photos, splitting, gestures, title, whole-earth button, the back and All photos orbs, loading, Reduce
  Motion, VoiceOver, and the iPad page.
- Draw land and lights in one UIKit view driven by the camera, not in SwiftUI state per frame. Aim for 120 frames a second, at
  least 60. If the coastline is too slow while moving, draw a coarser one until it rests.
- Lay out Apple's label and Legal link above the bottom bar.
- Until Task 3, tapping a light does nothing and the middle button isn't shown.

**Looks from the mockup.** Sky `#05070D`. Sea: radial from `#0D1730` (up and to the left of the center) to `#060A18`. Land:
`#26314F` at the top to `#18213B` at the bottom. Coast: `rgb(140,170,255)` at 34%, 0.6 to 1.4 pt. Borders: the same color at
20%, fading in between scales 300 and 600. Rim: `rgb(96,140,255)` at 42%, fading out by 1.2 × the radius. Light: radial, from
`rgb(255,248,230)` through `rgb(255,220,160)` at 12% of the radius and `rgb(255,160,70)` at 32% opacity at 35%, to clear; added
together where they overlap. Ring of a round photo: `#FFE3B0`, 1.5 pt, glow `rgb(255,190,100)` at 60%, 18 pt. City 13 pt semibold
white, count 12 pt `#FFD9A0`.

### Task 3: Tapping a light, and people
- The ring, the slide, the sheet with its two heights, the year grid, the Viewer over the light's photos, switching and closing.
  On a wide iPad page, the panel on the right.
- `PhotoSectionGrid` brings its own bottom bar: let it be used without one instead of copying it.
- The people panel and button, With and Only, loading, failure and no match. The title, counts, lights and an open sheet follow.
- Share the With · Only switch with People over time instead of copying it.

### Task 4: The Home tile
- The Bento tile at its three sizes, with the turn on each app opening. Reuse the page's drawing. The Book keeps its stand-in art.
- A tap opens Atlas on the tile's place.

**Measurements from the mockup.** Earth center and radius, from the tile's top left: large (350 × 204) 226, 150, radius 150;
wide (350 × 104) 268, 92, radius 92; small (169 × 160) 100, 108, radius 92. The earth tilts by 55% of the place's latitude, so the
place lands above or below the center. Round photo: 62, 46 and 48 pt. Lights: `3.5 + 2.7 × log10(photos + 1)` pt, ×0.8 on wide
and small.

### Task 4b: The photos page *(added 2026-12-23, after Task 4 and before Task 5)*
- On iPhone and on iPad pages under 800 pt, a tapped light pushes a page instead of the sheet: `PhotoSectionGrid` with its bottom
  bar and jump list, as `AllFavoritesView` uses it. The wide iPad keeps `AtlasPhotoPanel` at the side.
- The route carries the opened area, not group ids. The page follows library edits through `Atlas.Library.OpenArea`, keeps the
  people filter, and Atlas stays on the stack below it with its camera, filter and round photos.
- It zooms out of the tapped light, a crossfade with Reduce Motion. The light is drawn in UIKit, so the transition needs a small
  SwiftUI source view at its place on screen.
- The ring shows at once; a single tap opens after the double-tap wait. This also replaces the undo of a first tap, on the wide
  iPad too.
- Remove what only the sheet used: its heights, the handle and drags, the vertical map shift, and lifting the dock above it.
- If the iPad page changes width while photos are open, they close.
- Also in this task: the page opens, and the whole-earth button returns, with home in the center. Use the first of
  `LibraryIndex.homeCandidates` (`HomeLocator`), else `openingCenter`. From the Home tile the page opens with the
  tile's exact camera center (its tilt included) and no opening turn. Home stays the center when people are picked, and a library update never turns an earth that is already open.
- The tile's turn starts from home instead of the last place; without a known home, from the current tile camera. Prefer places
  at least 1,000 km from home when there are any, so the turn shows. The other rules for choosing a place stay.

### Task 5: Places goes away
- Remove Places, Tip the map, `AppSection.places` and what only they used (check `TimeSlider`, `PlaceRegion`, the `tip` debug
  route and their tests). A saved or restored section that no longer exists falls back to Home.
- iPad: Atlas as a section in the sidebar, by the same no-data rule. Sidebar trips open their trip page.
- One impossible day keeps naming a photo's trip, without `PlacesModel`; its panel layout for the Places page goes.
- Update `docs/v1-spec.md` (the screens table, §4, 5.2, 5.5, 5.6, 5.7, components, build order), `README.md` if it names Places,
  the mock server's README, and this plan's status.
