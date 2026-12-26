# Spell: Wide world

All mockups, picked and not: [mockup canvases](../mockups/README.md).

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
- **360° photos** always count: marked as equirectangular by the camera, and twice as wide as tall, which is the whole sphere.
- **Other pictures marked as equirectangular count as panoramas,** down to a square. Some phones mark every panorama this way,
  and an unfinished 360° photo looks the same. Taller than wide is left out: nobody turned around for it. *(2026-12-24)*
- **360° photos that lost their mark** (exporting can strip it) are found by their pixels: a 2:1 photo from the camera list whose
  left and right edges meet, and whose top and bottom rows are each one color. Each is looked at once, from its thumbnail. They
  don't count as new. *(2026-12-24)*
- Left out: tall panoramas, videos, trashed and archived photos.
- Until the camera list is there, only 360° photos count. The list is asked for only when the library has a wide photo and
  the spell is on Home or open. *(2026-12-25)*
- No new endpoints or API-key permissions.

## What a place is called

*(2026-12-24)* The town in large letters, and under it the state or country it is in: "Memphis", "Florida · July 2016". The state in
the United States, Canada and Australia, the country elsewhere.

- **Without a town** the large name is a landmark ("Kenai Fjords National Park"), else the state ("Alaska"), else the country. The
  server doesn't know the first two, so the app asks Apple Maps, once for each spot of about a mile, and keeps the answer on the
  device. Only the coordinates of wide photos without a town are sent. Apple's town is not used: for a glacier it is where its
  mail would go.
- Without a location the month and year are the large words.

## Which place

- **Shows on Home from the first photo.** *(2026-12-24)* The collection is expected to be small and to keep growing.
- **A new one goes first.** *(2026-12-24)* A photo that joined since the app last knew the whole collection is new until its page
  has been opened on it. With several, the one taken last goes first. The first time the app looks, nothing counts as new.
- **Otherwise a different place each day,** from midnight: at random from the ones shown longest ago, so none repeats until all
  have had a day.
- The tile and the page always agree. What was shown and what is known are kept on the device per server, not synced.

## The page

Pushed from All places. Measurements for 390 × 844 pt, from the mockup.

- **Arriving:** the ring picked on All places grows until you are inside it.
- **Inside:** the photo fills the screen's height. Dragging looks around, with a little momentum.
- **Moving the phone to look around is a setting, off at first.** *(2026-12-24)* A button left of Share, only while inside,
  switches it, and the device remembers. When it is on, **turning your body turns the view the same amount,** and phone and
  finger add up. The button is not there under Reduce Motion or without a motion sensor.
- **The edges of a panorama** stop softly. If you keep turning past one, turning back moves the view at once.
- **Up and down:** a panorama stays level. Inside a 360° photo the finger looks in every direction, and so does the phone.
  *(2026-12-24)*
- **The other places** are on **All places** (below), which lies under every photo: the back button always leads there, and from
  there Home. There is no swipe from photo to photo: it would always be in the way of dragging to look around. *(2026-12-24)*
- **Step out** and **Step inside** are one button, bottom middle. *(2026-12-24)* It took the place of a small picture of the whole
  photo with a window where you look, which said little that turning doesn't.
- **Zoom, inside, works as in the Viewer:** a pinch brings the photo closer or farther. A panorama that is
  farther away has night above and below it. A double tap goes to
  2.5 times and back. Zoomed in, a panorama can be looked up and down too. *(2026-12-24)*
- **Stepping out:** the button goes back to the ring, and so does a new pinch in from the farthest zoom. The ring
  turns slowly, a drag turns it, and a tap on it or a pinch out goes in.
- **The words:** the place's name in large light letters, under it the state or country, the month and year, and "360°" where it
  applies.
- **A tap** inside hides the words and buttons, so that only the photo is left; another tap brings them back. It
  doesn't open the Viewer, because the photo already fills the screen. *(2026-12-24)* With VoiceOver the buttons always stay.
- **Buttons** follow `docs/v1-spec.md` §4: back orb, Step out or Step inside in the middle, All photos on this photo, which flies there.
  Top right: the phone setting, then Share.
- **A hint,** "Drag to look around" ("Turn around, or drag" while the phone setting is on), shows the first time only, until the
  first drag or turn.
- **Loading:** the best cached picture at once, sharper ones as they arrive, never a blank wall.

## All places

*(2026-12-24)* What the Home tile opens. One ring for each visit along a winding path of light, smaller and smaller toward the
horizon: scrolling walks back in time. Mockup: **L2 · The path**, picked over L1 (one under the other) and L3 (a grid by year). L1
is the fallback should the path not work out.

- **It opens at the photo on the tile.** Back leads Home; from a photo it leads here.
- **A visit** is the photos of one place, within 30 km, with at most three days between one and the next. Without locations it is
  one day. Its ring shows a 360° photo first, then the panoramas, each newest first. The next photo's ring shows dimmed at the
  side, with dots under the words; a swipe sideways or a tap on it brings it over.
- **The front ring** turns slowly and has its words under it. The next ones have their name, and each year stands next to its first
  ring. Scrolling follows the finger, pulling the path nearer, and always rests at a visit.
- **The year bar** at the bottom, the same as under all trips and Saved days, walks to a year; the oldest is on the left. Of a
  long way only the last part is walked. There is no All photos button on a list; it is on the photo.
- **The page takes its colors** from the sky and the ground of the photos nearby, and they blend on the way.
- **A tap on any ring** grows it until you are inside. The back button shrinks the photo into its ring again. It is one movement of
  the same scene, about a second each way.
- Only the nearest rings are live scenes; those farther away are pictures of them, so a path of hundreds stays smooth.
- Under Reduce Motion nothing turns, the year bar jumps, and the pages change as usual. VoiceOver reads the photos as a list.

## Home tile (Bento)

Only the Bento tile changes; Book, Sky, Reading and Arrange keep their look. Their tap opens the page too.

- **The photo fills the tile and turns slowly,** and turns back at a panorama's ends. A 360° photo keeps going around.
- **Title block,** the standard one: emblem, then the place and year ("Grand Canyon, 2019"), then "Wide world". Without a
  location: the month and year.
- It moves only while it is on screen. A tap opens All places at its photo.

## Accessibility

- **Reduce Motion:** stepping in and out is a crossfade, the view doesn't follow the phone, and neither ring
  nor tile turns by itself. Dragging still works.
- **VoiceOver:** the photo reads "Panorama, Grand Canyon, October 2019, 3 of 14" ("360° photo, …"). It is adjustable,
  which turns the view. Next place, Previous place and Step out are custom actions, in 360° photos too.
- Tile: "Wide world: Grand Canyon, 2019".
- Touch targets are at least 44 pt.

## iPad

Same page over the full screen, by dragging or, if switched on, by turning the iPad. No layout of its own for now.
