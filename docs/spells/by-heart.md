# Spell: By heart

All mockups, picked and not: [mockup canvases](../mockups/README.md).

Defined 2026-12-23. Replaces the stand-in **Silver**. Owner decisions are dated. Anything not listed here follows
`docs/v1-spec.md` §5.2.

## What it means

Every other spell picks photos for you: by date, by color, by chance. Favorites are the only photos **you** picked. By
heart brings them back a wall at a time: they arrive grey, a heart beats once, and their color floods back.

It is also where all your favorites live. The app has no other place that shows them.

Mockups: the [design canvas](https://claude.ai/artifact/7EY3afEwChAPHjXVY5156e): C2 (the page), All favorites, and T1 (the
tile). *(2026-12-23)* Not picked: a mirror plate in a velvet case (A), a darkroom tray (B), rubbing tarnish off a silver
picture (C), a framed tile (T2) and a heart-shaped window (T3).

## As built before this spec

A stand-in: always on Home, a drawn silver frame, "Your favorites, in silver". It showed no photos and a tap did nothing.

## Rules

- **Name:** By heart, after the heart button. *(2026-12-23)* The saved spell id stays `silver`, so saved and synced
  arrangements keep their place.
- **Shows when** the library has at least 5 favorites. Until then, the tray of spells to add gives the reason "Needs 5 favorites".
- **What counts:** every favorite that isn't trashed, photos and videos. A heart given or taken away in the app counts at
  once. A video shows its still, with a small play badge.
- **On-device:** no new endpoints and no new API-key permissions.
- Dates are wall-clock dates (`LocalClock`).

## Which favorite comes next

- Favorites this spell has never shown come first, in random order. After that, the one shown longest ago.
- "Shown" means its color came back, on the page or on the tile. It is remembered on the device, separately for each
  server, and never synced. Favorites that are gone are forgotten.
- Swiping back goes through the favorites shown since the page opened, in order. Swiping forward again returns along the
  same ones before a new one comes. Going back doesn't change what was shown when.
- The next favorite is picked, and its photo loaded, while the current one is on screen.
- If the photo on screen loses its heart or is deleted, for example in the Viewer, the page moves on to the next one.
- If fewer than 5 favorites are left while the page is open, it keeps working with those. With none left it says "No
  favorites yet", and only the back orb stays.

## The page: a wall

*(2026-12-30, iPhone and iPad)* The page showed one favorite at a time in a tall frame, with black around it on iPad; to see
more you had to open another page. Now it is a wall of favorites, and all of them are on the same page. Mockups: row
"more than one favorite at a time" on the By heart page of the [iPad canvas](https://claude.ai/artifact/TSRev4hvmqJPvobJWeJSY2).
Picked: A, the wall. Not picked: B, the single frame with a strip of small favorites.

Pushed from Home.

- **The large favorite** hangs in the middle in its own shape, upright or wide; only panoramas are cropped (to 2.4 : 1). Its
  frame is a diagonal gradient of two colors from the photo's thumbhash, with a fine light edge on top, a soft shadow and a
  glow behind it.
- **Small favorites** hang around it in frames of their own colors and run off the edges of the screen. A page wider than
  tall has two columns on each side (14 photos). A taller page has a row above, a row below and photos at the sides (13 on
  iPad, 10 on iPhone). Each is close to its own shape. With few favorites, the ones there are spread over both sides.
- **Which small ones:** drawn at random, upright and wide in turn, and different from the wall before while there are enough.
  They don't count as shown; only the large one does.
- **The heart:** 30 pt, centered under the large frame. Not a button. Under it the date in the thin title style, then
  "Saturday · Banff · 7 years ago" (no place when the photo has none).
- **Tap a small favorite:** it trades places with the large one, and the heart beats. It counts as shown.
- **Tap the large one:** the Viewer, over all favorites, newest first.
- **Swipe** left for a new wall, right for the one before, which is as it was left. The swipe back from the screen's edge
  keeps working. Arrow keys do the same.
- **Bottom bar:** back orb; **All 312 favorites** in the middle (white capsule, the real number), which scrolls down to them;
  the All photos orb, which opens All photos on the large photo: it leaves its frame and flies there. **Top right:** share,
  which shares the large photo.
- **Background:** near-black.

## How a wall arrives

About 0.8 seconds from letting go. No waiting.

1. **Slide** (0.26 s): the wall slides out and the next one slides in, all grey and slightly dark.
2. **Beat:** the heart, grey until now, turns pink and beats once (to 1.38×), with one light haptic tap.
3. **Color** (0.55 s): color spreads from the heart over the whole wall, with a soft edge 170 pt wide, and the date fades in.

- A short drag settles back. More than 50 pt, or a flick, moves on. At the first wall, dragging right gives a little and
  settles back. A drag that starts up or down scrolls the page instead.
- Swiping during an arrival finishes it at once and moves on, so nobody has to wait.
- If a photo hasn't loaded, its thumbhash takes its place, and the photo fades in when it's there.
- Opened from the Home tile, the page shows the tile's photo in full color, standing still. Opened from Book, Sky, Reading
  or Arrange, it opens on the current favorite and plays its arrival once, without the slide.
- *(2026-12-25)* It can open at any favorite, for the photo page: that photo stands still in full color, counts as shown, and
  the way back starts there. If it isn't a favorite anymore, the page opens on the current favorite with its arrival.

## All favorites

*(2026-12-30)* Under the wall, on the same page; it was a page of its own. The tops of the first photos peek in behind the
bottom bar. Pull up, or tap the middle button.

- One section per year, newest first; within a year, newest first. The year and "41 favorites" are written on its first
  photo, a 2 × 2 cover: the year's newest favorite.
- It is the shared section grid, so select, share and delete work as they do elsewhere. While selecting, each cover has
  "Select all".
- **Bottom bar here:** back orb, **Back to the wall**, the jump list of years, and All photos on the year in view. Share is
  hidden.
- Tapping a photo opens the Viewer over all favorites. A photo that loses its heart leaves the page.

## Home tile (Bento)

Tile T1. *(2026-12-23)* Only the Bento tile changes; Book, Sky, Reading and Arrange keep their look, with the new name.

- **The photo fills the tile,** with the usual dark fade at the bottom. No frame.
- **Title block,** the standard one: the heart emblem (`heart.fill`) with "312 favorites", then "By heart".
- **Every time the app is opened,** at launch and when it comes back from the background, the tile brings one new favorite, as
  soon as it is on screen: the old photo fades into the new one in grey (0.35 s), the little heart in the title block turns
  pink and beats (to 1.6×), and the color spreads from it over the whole tile (0.85 s). No haptics. Then it stands still.
  At launch there is no old photo, so the first one simply starts grey.
- **A tap opens the page on the tile's photo.** Going back, the tile shows the photo the page was on. If the app was left on
  the By heart page, the page and tile keep their photo.
- The tile keeps its place while its first photo loads, so Home doesn't reshuffle.
- *(2026-12-23)* At rest the tile's heart has the same soft white as every other tile's icon. It turns pink only for its
  beat, as a new favorite arrives.
- *(2026-12-23, build)* The color waits up to 0.8 s for a photo that hasn't loaded. The tile never brings a favorite while
  the page is open (even covered by another page), and returning from the background with the page open owes it nothing.

## Accessibility

- **Reduce Motion:** no slide, beat or spreading color, on the page or the tile; the next wall crossfades in, in color.
- **VoiceOver:** the large photo is a button: "Favorite, Saturday, October 5, 2019, Banff". Small photos
  are buttons that make them the large one. Every photo can be adjusted: swipe up for the next wall, down for the one
  before, and the new large photo is announced. The heart is hidden from VoiceOver.
- Tile: "By heart: 312 favorites".
- Touch targets are at least 44 pt.
- The date and its line grow with the text size up to the first accessibility size, so they stay clear of the heart and the
  photos below.
