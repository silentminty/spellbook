# Spell: By heart

All mockups, picked and not: [mockup canvases](../mockups/README.md).

Defined 2026-12-23. Replaces the stand-in **Silver**. Owner decisions are dated. Anything not listed here follows
`docs/v1-spec.md` §5.2.

## What it means

Every other spell picks photos for you: by date, by color, by chance. Favorites are the only photos **you** picked. By
heart brings them back one at a time: a favorite arrives grey, a heart beats once, and its color floods back.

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

## The page

Pushed from Home. Measurements are for a 390 × 844 pt screen, from mockup C2.

- **The frame:** 362 × 540 pt, corner radius 30, starting 8 pt under the share button, so nothing covers it. Its color is a diagonal gradient of two
  colors taken from the photo's thumbhash, with a fine light edge on top and a soft shadow. No silver. *(2026-12-23)*
- **The photo** fills the frame, 14 pt in from its edge, corner radius 17. If there's a face, the crop moves to keep the
  largest one in view. A soft glow in the photo's color lies behind the frame.
- **The heart:** 30 pt, centered under the frame, 12 pt below it. Not a button.
- **Under it,** centered: the date in the thin title style ("october 5, 2019", 34 pt), then "Saturday · Banff · 7 years
  ago" (no place when the photo has none).
- **Bottom bar:** back orb on the left; **All 312 favorites** in the middle (white capsule, the real number); the All photos
  orb on the right, which opens All photos on this photo: it leaves its frame and flies there. **Top right:** share, which shares the photo.
- **Swipe** left for the next favorite, right for the one before. The swipe back from the screen's edge keeps working.
- **Tapping the photo** opens the Viewer on it, over all favorites, newest first.
- **Background:** near-black. No drifting color blobs.

## How a favorite arrives

About 0.6 seconds from letting go. No rubbing and no waiting. *(2026-12-23; first built at 1.15 seconds, which felt too slow)*

1. **Slide** (0.22 s): the photo slides out, tilting a little, and the next one slides in: grey and slightly dark, in a
   grey frame.
2. **Beat:** the heart, grey until now, turns pink and beats once (to 1.38×), with one light haptic tap.
3. **Color** (0.4 s): color spreads from the heart up through the photo, with a soft edge about 150 pt wide. The frame takes
   its color in the first 0.24 s of that, and the date fades in.

- A short drag settles back. More than 50 pt, or a flick, moves on. At the first photo, dragging right gives a little and
  settles back.
- Swiping during an arrival finishes it at once and moves on, so nobody has to wait.
- If the photo hasn't loaded, its thumbhash takes its place, and the photo fades in when it's there.
- Opened from the Home tile, the page shows the tile's photo in full color, standing still. Opened from Book, Sky, Reading
  or Arrange, it opens on the current favorite and plays its arrival once, without the slide.
- *(2026-12-25)* It can open at any favorite, for the photo page: that photo stands still in full color, counts as shown, and
  the way back starts there. If it isn't a favorite anymore, the page opens on the current favorite with its arrival.

## All favorites

Pushed from the page's middle button. *(2026-12-23)*

- Title "by heart", and under it "312 favorites · 2009 to 2026" (one year alone when they're all from the same year).
- One section per year, newest first; within a year, newest first. Each has its year, "41 favorites", and a mosaic with a 2 ×
  2 cover, the year's newest favorite.
- It is the shared section grid that Years ago today uses, so it has the same buttons: back orb (to the page), the jump list
  of years in the middle, All photos on the year in view at the right. Select, share and delete work as they do there.
- Tapping a photo opens the Viewer over all favorites. A photo that loses its heart leaves the grid.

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

- **Reduce Motion:** no slide, beat or spreading color, on the page or the tile; the next favorite crossfades in, in color.
- **VoiceOver:** the photo is a button: "Favorite, Saturday, October 5, 2019, Banff". It can be adjusted: swipe up for the
  next, down for the one before, and the new one is announced. The heart is hidden from VoiceOver.
- Tile: "By heart: 312 favorites".
- Touch targets are at least 44 pt.
- The date and its line grow with the text size up to the first accessibility size, so they stay clear of the heart and the
  bottom bar.

## iPad

Same page, centered. On a wide page the share button sits beside the frame, so the frame starts near the top. The frame keeps its proportions and grows to the height that's left, at most 620 pt wide.
