# Spell: Live portraits

All mockups, picked and not: [mockup canvases](../mockups/README.md).

Defined 2026-12-22. Owner decisions are dated. Points marked *(default)* were settled without the owner; change
them freely. Anything not listed here follows `docs/v1-spec.md` §5, whose Live portraits row this document replaces.

**See also** `gallery-wall.md` (2026-12-23): the wall in other spells.

## What it means

A Live Photo keeps about 1.5 seconds before and after the shot, and almost nobody watches that moment. Live
portraits makes it the point: **your Live Photos hung on a gallery wall, and the portrait in front of you wakes.**
Mockups: canvas rows "Live portraits — what the tap opens" (A–E) and "Live portraits — the Home tile (Bento)"
(T1–T4). The owner picked **A · Gallery wall** for the page and **T4 · Lenticular plate** for the tile.
*(2026-12-22)*

## As built before this spec

For reference; the rules below replace it.

- Card: a dark warm wall with the newest 4 Live Photos in gilt frames (3 on wide, 2 on small), each in its photo's
  shape; every ~8 s one plays its motion once, muted.
- Tap: the Viewer over every Live Photo, newest first. No page of its own.
- Viewer: a Live Photo plays only while you touch and hold it (with sound, looping).

## Rules

- **Shows when** the library has at least one Live Photo (an image with a motion video). Unchanged.
- **Trashed assets never count.**
- **Built for tens of thousands of assets** and thousands of Live Photos: the wall's layout is plain numbers worked
  out once per room, only the frames on screen are drawn, and **only one motion video plays at a time** anywhere on
  the page.
- **Data, no new permissions:** the list of Live Photos comes from the library index the app already loads
  (`Asset.isLivePhoto`, `city`, `isFavorite`, local date). The motion is the Live Photo's video from the video
  endpoint the app already uses. A person's Live Photos come from `PeopleStore.assets(for:)` (already used by
  People over time), filtered to Live Photos.
- Dates use the photo's local wall-clock date (`LocalClock`).

## Home tile: the lenticular plate (Bento)

Canvas T4. Only the Bento layout changes; Book, Sky, Reading and Arrange keep today's wall art (Home changes go to
Bento only). *(2026-12-22)*

- **Today's portrait:** favorite Live Photos first, one a day, rotating through them by day number
  (`SpellBento.dayNumber`, stable within a day); with no favorite Live Photos, the same rotation over the newest 30.
  The owner agreed to "favorites with named people first" *(2026-12-22)*, but the library index has no people per
  asset, so v1 uses favorites only *(default)*; adding the people part needs a server lookup.
- **The plate:** the portrait behind a ridged glass plate in a gilt rim. A soft light band slides across the
  ridges, and the plate turns a little (up to about 18° about its vertical axis) **with the phone's tilt**, and the
  moment moves with it: tilted one way shows the start of the motion, the other way the end, level is the photo.
  Tilt comes from Core Motion (no permission prompt), measured from how the phone was held when the tile came on
  screen, about ±20° for the full range, smoothed.
- **When the phone is still** (or has no motion sensor, as in the Simulator), the plate rocks slowly by itself
  (about an 8 s cycle), as in the mockup, until the phone moves again. *(default)*
- **Frames, not video playback:** the tile decodes about 20 small frames of the motion once (on the device), keeps
  them in memory, and shows the frame for the current tilt. Until they're ready it shows the photo.
- Sizes, as in the mockup: **large**: plate leading, title and "Tilt to move time"
  (with a small phone glyph that tilts) bottom trailing; **wide**: kicker "Live Photos", title and line leading,
  plate trailing; **small**, its usual size since 2026-12-23, like Palette's: the photo fills the tile, with the ridges, the
  light band and the moving moment but no rim or turning, and the line and title on it.
- Motion runs only while the tile is at least 40% on screen, the app is active and the Viewer is closed. **Reduce
  Motion:** no turning, no rocking, the photo only.
- VoiceOver: one button, "Live portraits: <city>, <Mon YYYY>". **Tap** opens the page
  with this portrait in front, awake.

## The page: the gallery wall

A pushed page from Home (back orb wears the spell's emblem). The Book, Sky, Reading and Arrange casts open it too
(they used to open the Viewer).

- **Look:** the mockup's dark warm wall (radial gradient), a gilt picture rail along the top, the floor below the
  wall with a thin gilt skirting line. Title "Live portraits" in the shared thin display style, a subtitle line
  under it, the room pills under that. Whole page dark; status bar light.
- **The hang:** one long horizontal wall, **oldest on the left, newest on the right**, opening at the newest end
  *(2026-12-22, was newest first; time runs the same way as the timeline ruler)*, scrolling sideways. Frames hang in **bays** (a tall
  single frame, or two smaller frames stacked), each frame in its photo's shape with the same area for any shape
  (`Spells.portraitSize`), sizes and vertical positions varied per bay by a hash of the asset id (stable across
  launches). Top-row frames hang from the rail on two thin wires. A **brass year plaque** ("2024") hangs on the
  wall where a new year starts, so walking the wall walks through the years.
- **Museum label** under every frame: cream card, dark text, "City · Jul 2024" (just "Jul 2024" without a city).
- **Waking:** while the wall scrolls, nothing plays. When it comes to rest, after about 0.4 s the frame nearest the
  middle of the screen **wakes**: a warm spotlight fades in above it, its glow brightens, and its motion plays
  once, **muted**, then settles on the photo. The other frames sit slightly dimmed. Scrolling again stops it.
  A small "LIVE" badge shows on the frame while it plays.
- **Subtitle:** "86 portraits · oldest to newest"; in a person's room "Maya · 214 portraits".
- **Rooms** (glass pills, 44 pt targets): *(2026-12-22)*
  - **All**: every Live Photo.
  - **Favorites**: favorite Live Photos. Hidden when there are none.
  - **People**: shows a row of named faces (`PeopleStore.named`, most photographed first) under the pills.
    **Until a person is picked, the wall shows every Live Photo with a named person** *(2026-12-22, was everyone)*.
    Picking one face rehangs the wall with only that person's Live Photos; one person at a time *(2026-12-22)*;
    tapping the face again goes back to all named people. A person with no Live Photos shows a short line ("No Live Photos of Maya yet") on the
    empty wall.
  - ~~**Years**~~: replaced by a month strip in the bottom bar *(2026-12-22)*: a tick for every month with portraits
    (a taller, labeled tick where a year starts), oldest to newest, sliding under a fixed center marker with the
    front month ("Jul 2024") above it. Scrolling the wall slides the strip with it; dragging or flinging the strip
    slides the wall, both following the finger; a tap brings that month to the middle.
- **All photos** (bottom right, on the wall and in Step closer): the portrait in the spotlight leaves its gilt frame and
  flies into its tile in All photos. *(2026-12-24)*
- **Zoom** *(2026-12-22)*: pinch the wall, from half size out to a typical frame almost filling the wall's height;
  zoomed in, the wall also scrolls up and down.
- **Rehanging** (changing room): the frames fade and the new hang fades in from the start of the wall
  (crossfade under Reduce Motion).
- **Opening on a portrait:** from the tile, the wall opens scrolled so that portrait is in front, and it wakes.
  From any other cast, the wall opens at its start.
- **iPad:** the same page; the wall is taller (three frames high where the bays allow) and uses the full width.
- **Reduce Motion:** nothing plays by itself; the front frame still gets the spotlight; touch and hold in Step
  closer still plays.
- **VoiceOver:** each frame is a button, "City, Jul 2024, Live Photo" (sorted along the wall); the year plaques are
  headings; the wall offers "Next year" / "Previous year" actions.

## Tap a portrait: Step closer

The owner likes this better than going straight to the Viewer, but the Viewer keeps the app consistent: build it,
test it, then decide whether it stays. *(2026-12-22)* Keep it in its own view with one call site, so that
switching the tap to "open the Viewer" is a one-line change.

- **Tap a frame:** it lifts off the wall and grows to fill most of the screen, still in its gilt frame (a matched
  move from its spot on the wall); the wall darkens and blurs behind it. The museum label grows with it and sits
  under the frame, with the date in full ("Tuesday, July 14, 2024 · Algarve").
- On arrival its motion plays **once, muted**. **Touch and hold** plays it with sound for as long as you hold.
- **Swipe left or right:** the next or previous portrait on the wall, in wall order; the wall scrolls behind it so
  that closing lands on the right frame.
- **Open:** a glass "Open" button (and a tap on the photo) opens the Viewer over the current room's list, on this
  photo.
- **Close:** the back orb, a swipe down, or a tap outside the frame: it flies back into its place on the wall.
- Reduce Motion: crossfades instead of the flight. VoiceOver: the photo is one element with Open / Next / Previous
  / Close actions.

## Viewer: Live on or off, remembered

*(2026-12-22)*

- The Viewer's **LIVE badge becomes a button** (44 pt touch area): **on**, every Live Photo plays its motion once,
  **muted**, when you land on it, then settles on the photo; **off**, it stays still.
- **Touch and hold** still plays the motion with sound, looping, either way (as today).
- **Starts on.** The choice is saved on the device (UserDefaults, like the spell order) and applies to every Live
  Photo everywhere the Viewer opens, across launches.
- Off shows the badge struck through (`livephoto.slash`), on shows `livephoto` (`livephoto.play` while playing).
  VoiceOver: "Live playback, on" / "off", a button; the hint still says touch and hold plays.
- Under Reduce Motion nothing plays by itself; the setting is kept for when it's turned off.
- Step closer follows the same rule for its arrival play.

## Lore and copy

- Arrange blurb (`SpellLore.blurb`): "Your Live Photos on a wall. The one in front of you wakes."
- Home subtitle stays "Now and then one moves." (`SpellSubtitle`).
