# Plan: Wide world

Builds what `docs/spells/wide-world.md` describes; that document is the source of truth. Do **one task per session**, in order.
Each task ends with: build check, all unit tests, commit on `v1`, report, stop. Test on the simulator with `Tools/MockServer`
only.

## Status

Tasks 1 to 4 are built. After trying it, the swipe between places and its ticks (Task 3) were replaced by a shelf of little rings, All places, and
a tap inside hides the controls instead of opening the Viewer. `docs/spells/wide-world.md` describes it as it is now.

## Where things are

- The stand-in: `SpellID.wideWorld` in `Derive/Spells.swift` (raw value `wide-world` stays, and so does its usual size, wide); its
  words in `Derive/SpellLore.swift` and `Features/Home/Spells/SpellSubtitle.swift`; its art in `StandInSpellCard.swift` and
  `SpellArrange.swift`; its tap in `SpellCaster.swift`; its Bento card in `SpellDeck.swift`.
- `Asset.isPanorama` (360° or at least 2.3 wide) and `Asset.isPhotoSphere` in `Data/Asset.swift`.
- The camera list: `Data/CameraPhotoStore.swift` (`cachedIDs(library:)`, `load()`), created in `App/Session.swift`
  (`configureCameraPhotos`). `Data/DaydreamStore.swift` shows how a store uses it, and how it tells a complete library from a
  partial one (`library.hasFreshCompleteTimeline`).
- Store models to follow: `Data/ByHeartStore.swift` and `Data/SpinStore.swift`; their observers are in `Session.observeSpinLibrary`.
- The 360° viewer, `Features/Viewer/PhotoSphereView.swift`: `SphereImage` (decoding and GPano crop), `SphereMath` (yaw, pitch,
  geometry, phone attitude to view). Reuse these; don't change how the Viewer behaves.
- Motion: `Media/SharedDeviceMotion.swift` (`start`/`stop` with a token). Images: `Media/ImagePipeline.swift` (`bestCached`,
  `image(_:_:maxPixel:)`, sizes thumbnail, preview, fullsize).
- Orbs: `BackOrb` and `TimelineOrb` in `App/DialBar.swift`. The flight into All photos: `Features/AllPhotos/PhotoFlight.swift`, used
  by `SpinView.swift`. Sharing: the shared helper the other spell pages use.
- Routes, back targets and `openDaydream` as a model: `App/Router.swift`; destinations and debug routes: `App/RootView.swift`.
- Tile standard: `SpellCardShell` (`SpellDeck.swift`) and `SpellKickerLabelStyle` (`YearsAgoTodayCard.swift`). `DaydreamCard.swift` is
  the closest tile: a photo filling it, with the same title block.

## Tasks

### Task 1: The rules, the store and mock panoramas
- **Pure rules** in `Derive/WideWorldRules.swift`, `nonisolated`, tested:
  - which photos count, given the assets, removed ids and the camera ids (nil while unknown: 360° photos only);
  - the order (newest first), and today's place: new ones first, else a random one of those shown longest ago, stable for the day.
    The random generator and the day are passed in;
  - what is known and what is new. Only a complete library may set or change the known list, so a half-loaded timeline never
    makes old photos look new. An empty first look counts as a look;
  - how far a panorama goes around: `ratio × 1.0` radians, at most 5.2; a 360° photo, 2π. (A phone panorama covers about
    1 radian from top to bottom, so turning your body matches the photo.)
- **The store,** `Data/WideWorldStore.swift`, one per `Session`, shared by page and tile: the places, today's place, `markOpened`,
  availability, and midnight. It loads the camera list only when a wide photo that isn't 360° exists, and a failed load keeps
  what it had. It follows removals without picking a new place, unless today's place itself is gone. Saved on the device per
  server. Library work runs off the main actor and is fast with 100,000 assets.
- **Availability:** from the first photo that counts; otherwise "Needs a panorama or 360° photo". The tile stays the stand-in for
  now. Update the tests that list Wide world among the stand-ins that are always available.
- **Mock server:** a few real panoramas (about 4:1, drawn, with a horizon and something different along the width) with camera
  details, a location and different years, a wide picture without camera details, and a 360° picture that is 2:1 with enough
  detail to see where you look. Update its README.

### Task 2: Standing inside
- `Route.wideWorld` with its back target, `Router.openWideWorld(at:)`, `SpellCaster` for every Home layout, and the debug
  route `wideworld`. New files in `Features/WideWorld/`.
- **One 3D scene** (SceneKit, as in `PhotoSphereView`), made so Task 3 can move the camera out of it: the photo is a wall
  around the origin and the camera stands in the middle.
  - A panorama is a part of a cylinder with radius 1, seen from inside. Its height is `sweep ÷ ratio`, so nothing is stretched.
    The camera's vertical field of view is just small enough that the photo fills the screen in the middle, in every
    orientation. Bands never show above or below.
  - A 360° photo uses `SphereMath.geometry` with its crop. The Viewer's 75° field of view is the start.
- **Turning:** phone and finger add up. The phone counts only when its setting is on (off at first; added after Task 3). For a panorama only the turn around the vertical counts. The math goes into a pure, tested
  type: anchor, drag offset, momentum, the soft stop, and moving the anchor at an edge so turning back responds at once.
  Motion runs only while the page is on top and the app is active, and starts again from the current view.
- **Images:** the best cached one first, then preview, then fullsize when the preview is less sharp than the screen. Decode off
  the main actor, at most 8,192 pixels on the long side; keep at most two large textures. A 360° photo needs its GPano crop, so it
  uses the original file like `PhotoSphereView`; share that loading instead of copying it.
- **The page around it:** title, words, strip, Share, back, All photos with its flight, the tap into the Viewer, hint, loading
  and empty states, Reduce Motion, VoiceOver. Opening it calls `markOpened`. When its photo is deleted, it goes to the next place.
- Turning must not redraw SwiftUI for each frame: the strip's window is moved by the same UIKit coordinator as the camera.

**Looks from the mockup** (390 × 844): "Wide world" 20 pt heavy at 20, 24. Place 44 pt ultralight, top 646; date 15 pt semibold under
it. Strip 204 × 48 pt centered at y 754, radius 16, picture 196 × 36 with radius 10, the rest dimmed with 55% black, the window with
a 2 pt white edge. Orbs 44 pt at y 756 and at y 14. Fades: top 130 pt to 50% `#060812`, bottom 330 pt to 78%. Hint at y 600.

### Task 3: The ring and the other places
- **The ring** is the same wall seen from outside: the camera moves from above and in front into the middle, in one eased
  movement of about 1.05 s, and back. No swap of pictures that can be seen. A 360° photo is a ring of its middle, about 38° up
  and down, as a cylinder; inside, the full sphere takes over once the camera is in the middle, where both look the same.
- The near side of a full ring is glass: about 30% opacity, so the far side and the figure show through. A soft light on the
  floor, and behind it a glow in the photo's color. The white figure is about a quarter of the ring's height.
- Arriving (ring for 1.1 s, then in), Step inside, Step out, tap, pinch, and the slow turn (about 9° a second; a panorama turns
  back at its ends).
- **The other places:** a swipe up or down (not inside a 360° photo, where the finger looks up and down), following the finger, one screen per place, settling in about 0.3 s, with resistance
  at the first and last. The neighbor loads ahead; at most two scenes exist, and none is made during the drag if it can be made
  before. Ticks at the right edge show where you are: at most 7, the current one longer. They aren't buttons.
- Each place remembers where you looked while the page is open. A place you swipe to counts as opened.
- Reduce Motion and VoiceOver for all of it.

**Looks from the mockup:** ring center at y 384, 324 pt wide, 170 pt high, seen from about 24° above. "Step inside" is the white 48 pt
capsule at y 754, 16 pt bold. Step out sits left of Share, 8 pt apart. Ticks 10 or 20 × 3 pt, 44 pt apart around y 422, 14 pt from
the edge.

### Task 4: The Home tile and the documents
- The Bento tile at its three sizes. Book, Sky, Reading and Arrange keep the stand-in art.
- The photo moves with one Core Animation animation, not a timer and not SwiftUI state, and stops off screen, in the background and
  under Reduce Motion (then it shows the middle). It must not make Home drop frames while scrolling: decode a picture of the
  size needed, off the main actor, before it appears.
- Opening the page from the tile starts on the tile's photo.
- Update `docs/v1-spec.md` (screens table, 5.2, components, build order), `README.md` if it names the spell, comments that call
  Wide world a stand-in, and this plan's status.

**Looks from the mockup:** the whole photo's height is 300 pt on large (350 × 204), 210 on wide (350 × 104), 230 on small (169 × 160),
centered on the middle of the photo; a 360° photo uses its middle 41% as that height. Speed about 16, 11 and 12 pt a second. Fade:
from the bottom on large and small, from the left on wide.
