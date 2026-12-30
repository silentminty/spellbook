# The tile becomes the page

**Status:** built for iPhone, Bento layout only. *(2026-12-25)*

Years ago today opens by letting the photo on its tile grow into the page, and closes by putting it back. All other spells open the
same way. What they share is the idea and the pace; where the photo lands belongs to each spell.

> What is on the tile becomes what is on the page.

## What happens

| Spell | From the tile | On the page |
|---|---|---|
| **Daydream** | The photo closest to now | Grows until it fills the screen and melts into the sky. Then the clock, the sky line and the buttons appear |
| **By heart** | The favorite, in color | Lands in its frame, which waits empty |
| **Spin** | The photo | Lands on the wall as the projected slide. The tray doesn't travel: it fades out on the tile and in on the page, and the other way round on the way back *(2026-12-26)* |
| **Live portraits** | Today's portrait (in the large and wide tile: the photo in the plate) | Hangs itself in its empty gilt frame on the wall |
| **Atlas** | The earth, turned as it is | Grows and moves to the middle while the tile opens to the whole sky. The tile's words fade |
| **Palette** | The small fan of months | Opens into the big fan. This month's chip lifts out and shows its photo |
| **People over time** | The face you tap | Grows into the portrait. The page then fades to that person's newest photo; the face stays in place. Back: the tile keeps the photo you were on until the next day, and the page opens on it again |
| **Wide world** | The turning photo | Bends into its ring on the path, in one movement of the real scene. Back: the tile goes on with the photo you were on, for the rest of the day |
| **Trips** | The latest trip's map; on the small tile its photo | The map takes its place among all trips; the photo takes its place on the map |

- **Pace:** 0.3 s, as Years ago today (0.22 s for everything on iPad, *2026-12-30*); Wide world 0.5 s in and 0.4 s back. *(2026-12-26; first built at twice that, which felt slow)* The photo starts at once and its crop changes smoothly on the way, so a face never jumps.
- The tile's words fade as the photo leaves. Its place on Home stays dark while the photo is away.
- **Back** (the round button) returns the photo into the tile. When the page moved on to a photo the tile doesn't show (another
  time of day in Daydream, another portrait on the wall), that photo flies home and dissolves into the tile's own. *(default)*
- The swipe from the left edge does the same as the round button. *(2026-12-25)*

**The fan at the top of Home** follows the same idea: its front photo grows into the Viewer. If you swipe on to another photo of that
day, the fan turns to it, and closing leads back to that card. For a photo of another day the fan stays as it was. *(2026-12-25)*

The front card is already nearly as large as the photo in the Viewer, so growing alone hardly shows. The photo therefore
straightens and comes a little closer on the way, while the other cards slide off past the edges of the screen. Closing brings
them back from there (`FanFlight`). *(2026-12-26)*

## When it is an ordinary push or pop

- **Open tiles with animation** is off in Settings › Home (iPhone; on by default, kept per device). The fan then uses the
  system's zoom. *(2026-12-26)*
- Reduce Motion, iPad, Charms and the other layouts, or a page opened from the photo page.
- People over time when the person on the page isn't among the named people, and Trips when that trip is scrolled out of view: the way back.
- The tile is less than a quarter on screen, or has no photo yet.
- Spin while the tile is still picking a day: the page then opens spinning, as before.
- If the page can't show the photo within about a second, everything fades to the page as it is.

## Limits

- No new requests, endpoints or API-key permissions.
- Touches wait until the photo has landed. VoiceOver never sees the traveling picture.
