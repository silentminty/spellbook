# Spell: Wide world

Defined and approved 2026-12-24. Owner decisions are dated. Anything not listed here follows `docs/v1-spec.md` §5.2.

## What it means

**Stand there again.** A panorama is the only photo you took by turning around. So you turn again: the photo fills the screen's
height, the phone is a window into it, and dragging, or turning your body if you switch that on, shows the rest. 360° photos
are part of it. *(2026-12-24)*

Mockups: the [spells canvas](https://claude.ai/artifact/JLBpzExCmugHyLyHByvcxh), page "Wide world". Picked: **A + B · Ring,
then window** and tile **T1 · The slow turn**, over C and T3 (a 360° photo as a little planet) and T2 (the ring as a tile).
*(2026-12-24)*

## As built before this spec

- A stand-in, always on Home: two drawn ridges panning over a dusk gradient, "Your panoramas, panning". No photos, no tap.
- The Viewer shows panoramas flat with sideways panning, and 360° photos as a sphere. That stays as it is.

## Which photos

- **Panoramas:** images at least 2.3 times as wide as tall that kept their camera's details, from the shared camera list
  (`docs/spells/daydream.md`). That leaves out banners and cropped screenshots.
- **360° photos** (equirectangular) always count, with or without camera details.
- Left out: tall panoramas, videos, trashed and archived photos.
- Until the camera list is there, only 360° photos count. The list is asked for only when the library has a wide photo.
- No new endpoints or API-key permissions.

## Which place

- **Shows on Home from the first photo.** *(2026-12-24)* The collection is expected to be small and to keep growing.
- **A new one goes first.** *(2026-12-24)* A photo that joined since the app last knew the whole collection is new until its page
  has been opened on it. With several, the one taken last goes first. The first time the app looks, nothing counts as new.
- **Otherwise a different place each day,** from midnight: at random from the ones shown longest ago, so none repeats until all
  have had a day.
- The tile and the page always agree. What was shown and what is known are kept on the device per server, not synced.

## The page

Pushed from Home. Measurements for 390 × 844 pt, from the mockup.

- **Arriving:** the photo stands around a small white figure as a ring: an arc for a panorama, a full circle for a 360° photo.
  After about a second it carries you inside in one movement of about 1 second. A touch before that leaves you at the ring.
- **Inside:** the photo fills the screen's height. Dragging looks around, with a little momentum.
- **Moving the phone to look around is a setting, off at first.** *(2026-12-24)* A button left of Share, only while inside,
  switches it, and the device remembers. When it is on, **turning your body turns the view the same amount,** and phone and
  finger add up. The button is not there under Reduce Motion or without a motion sensor.
- **The edges of a panorama** stop softly. If you keep turning past one, turning back moves the view at once.
- **Up and down:** a panorama stays level. Inside a 360° photo the finger looks in every direction, and so does the phone.
  *(2026-12-24)*
- **The other places** are on **All places** (below), behind a list button at the top right, inside and at the ring. There is no
  swipe from photo to photo: it would always be in the way of dragging to look around. *(2026-12-24)*
- **The strip** at the bottom shows the whole photo with a bright window where you look. Drag it to turn. At the ring, **Step
  inside** takes its place.
- **Stepping out:** a button at the top right goes back to the ring, and so does pinching in. The ring turns slowly, a drag turns
  it, and a tap on it goes in. Pinching out brings the ring closer, up to three times, and it stays that close; pinching on past that
  goes in. *(2026-12-24)*
- **The words:** the place in large light letters, under it the month and year, and a small "360°" where it applies. Without a
  location the month and year are the large words, with nothing under them.
- **Tapping the photo** inside hides the words and buttons, so that only the photo is left; another tap brings them back. It
  doesn't open the Viewer, because the photo already fills the screen. *(2026-12-24)* With VoiceOver the buttons always stay.
- **Buttons** follow `docs/v1-spec.md` §4: back orb, the strip in the middle, All photos on this photo, which flies there. Top right:
  Step out, the phone setting, All places, then Share.
- **A hint,** "Drag to look around" ("Turn around, or drag" while the phone setting is on), shows the first time only, until the
  first drag or turn.
- **Loading:** the best cached picture at once, sharper ones as they arrive, never a blank wall.

## All places

*(2026-12-24)* Every panorama and 360° photo in one list, newest first. Each is a card as wide as the page, showing the whole
photo, with its place and the month and year under it, and a "360°" badge on the photo where it applies. The one you came from has a white edge. A tap
goes back to the page, standing inside that photo. Opened from inside, the photo flies into its card, as it does into All photos. With only one place there is no list button.

## Home tile (Bento)

Only the Bento tile changes; Book, Sky, Reading and Arrange keep their look. Their tap opens the page too.

- **The photo fills the tile and turns slowly,** and turns back at a panorama's ends. A 360° photo keeps going around.
- **Title block,** the standard one: emblem, then the place and year ("Grand Canyon, 2019"), then "Wide world". Without a
  location: the month and year.
- It moves only while it is on screen. A tap opens the page on its photo.

## Accessibility

- **Reduce Motion:** the page opens inside, stepping in and out is a crossfade, the view doesn't follow the phone, and neither ring
  nor tile turns by itself. Dragging still works.
- **VoiceOver:** the photo reads "Panorama, Grand Canyon, October 2019, 3 of 14" ("360° photo, …"). The strip is adjustable and
  turns the view. Next place, Previous place and Step out are custom actions, in 360° photos too.
- Tile: "Wide world: Grand Canyon, 2019" (starts with "Today's spell," when large).
- Touch targets are at least 44 pt.

## iPad

Same page over the full screen, by dragging or, if switched on, by turning the iPad. No layout of its own for now.
