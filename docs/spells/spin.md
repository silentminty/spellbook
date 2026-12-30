# Spell: Spin

All mockups, picked and not: [mockup canvases](../mockups/README.md).

Defined 2026-12-23. Owner decisions are dated. Anything not listed here follows `docs/v1-spec.md` §5.2.

## What it means

Years ago today is what the calendar brings back. Spin is **a day you'd never have gone looking for**: you give it a
push, it runs for about a second, and you are somewhere else. The object is a **slide projector**: a round tray with a
slide for each day, and one of them lit up on the wall.

Mockups: the [design canvas](https://claude.ai/artifact/7EY3afEwChAPHjXVY5156e), row "Spin — the projector, with a
bigger photo" (C2, the page; T3b, the tile). Picked over a picture disc (A) and three photo reels (B). *(2026-12-23)*

## As built before this spec

For reference; the rules below replace it.

- Card: three reels (year, month, day) spin and stop on a random day with photos, every such day equally likely. Then
  the Viewer opens on that day's newest photo. No page of its own, and the spin takes several seconds.

## Rules

- **It always lands on one day.** *(2026-12-23)*
- **Fast:** about a second and a half from push to settled photo. The old spin was much too slow. *(2026-12-23)*
- **Shows when** the library has at least 20 assets, as before.
- **On-device:** no new endpoints and no new API-key permissions.
- Trashed assets never count. Days are wall-clock days (`LocalClock`).

## Which day

- **Days worth landing on:** at least 4 photos, or a favorite. All such days are equally likely.
- **Left out:** the last 21 days, and the last 30 days it landed on (remembered on the device; at most half of the days
  that qualify, so a small library keeps spinning).
- **When nothing is left,** drop the limits in this order until a day qualifies: recent landings, "worth landing on",
  the last 21 days.

## Which photo

People and landscapes, not photos of paper. *(2026-12-23)*

- Look at up to 8 of the day's photos: favorites first, then others spread over the day. A video's still is used only
  when the day has no photos.
- Check each thumbnail on the device with Vision's image classification:
  - **Paper, never shown if anything else will do:** document, receipt, screenshot, printed page, handwriting,
    whiteboard, diagram, map, book.
  - **Preferred:** people, adult, child, outdoor, sky, mountain, beach, forest, ocean, sunset or sunrise.
- **Order:** a favorite that isn't paper; then a preferred photo; then anything that isn't paper.
- **A day where every photo checked is paper is skipped** for another day. After 6 days, take the last one anyway:
  Spin never fails to land.
- If a thumbnail can't load or Vision fails, the photo counts as "not paper, not preferred".
- **The check never slows the spin.** The next day is picked, checked and its photo loaded while the current one is on
  screen. If someone spins again before it's ready, the tray keeps running for at most 1 more second, then lands on the
  day without the check.

## The page

Pushed from Home. The measurements are for a 390 × 844 pt screen, from mockup C2.

- **The wall:** the photo, 362 × 420 pt, corner radius 6, starting just below the safe area (54 pt from the top), filled
  edge to edge. If there's a face, the crop moves to keep the largest one in view. A soft glow in the photo's color lies
  behind it, with a faint light spot and darker edges on it.
- **On the photo,** bottom left over a dark fade: the date in the thin title style ("october 5, 2019", 38 pt), and under
  it "Saturday · Banff · 41 photos" (no place when the day has none). The place is the day's most common city.
- **The beam:** a soft cone of light from the raised slide up to the photo's bottom edge.
- **The tray:** a round tray seen from the front and above, 351 pt wide, with 56 slides standing in it. Each slide's
  color comes from a real day (its thumbhash), spread over the library from oldest to newest. The day's own slide, a
  white frame with its photo in it, stands raised at the back. The year is in the middle.
- **Bottom bar:** back orb on the left, **Spin again** in the middle (white capsule), the All photos orb on the right,
  which opens All photos on this photo: it leaves the wall and flies into
  its place in the grid while the page fades. *(2026-12-24)* This is the button rule in `docs/v1-spec.md` §4. *(2026-12-23)*
- **Tapping the photo** opens the Viewer on it, over the whole library, so you can swipe on from there.
- **Background:** the room is painted in the photo's three main colors: two on the wall and a darker one for the floor.
  Pale colors are dimmed, so the projector's light still shows. The paint changes with the photo. It replaced plain
  near-black. No drifting color blobs here. *(2026-12-30)*

## The spin

About 1.45 s in all:

1. **Melt** (0.1 s, and 0.2 s into the tray's run): the photo blurs but keeps its colors, the beam goes out and the slide
   sinks into the tray. The blurred photo stays on the wall until the next one; the wall never goes black or to one
   flat color.
   *(2026-12-23)*
2. **The tray runs** (0.8 s): a bit more than one turn, starting fast and slowing down. The year in the middle flickers
   through the years.
3. **The new photo** (0.55 s): the new slide pops up out of the tray with a small bounce, the blurred photo turns into
   the new one, the beam shoots up, and the new photo sharpens. The date fades in last. *(2026-12-23)*

- **To spin:** press Spin again, or swipe the tray left or right. The tray follows the finger, and letting go spins it in
  that direction. A tiny drag settles back without spinning.
- **Haptics:** light ticks as slides pass, at most one every 55 ms, and one firm tap when the slide drops. No sound.
- Input during a spin is ignored.

## Home tile (Bento)

Tile T3b. Only the Bento tile changes; Book, Sky, Reading and Arrange keep their look. *(2026-12-23)*

- **The photo fills the tile,** like Live portraits and Trips, with a dark fade at the bottom.
- **The tray sits in front** at the bottom right, cut off by the tile's edge, with its slide raised:

| Tile | Size | Tray scale (page tray = 0.9) | Tray's top left corner |
|---|---|---|---|
| Large | 350 × 204 | 0.5 | 160, 116 |
| Wide | 350 × 104 | 0.38 | 206, 44 |
| Small | 169 × 160 | 0.36 | 84, 100 |

- **While the tray runs,** the old photo stays on the tile, blurred, so its colors never drop to a flat one; the new photo
  fades in over it and sharpens. *(2026-12-23)*
- **While the library loads,** the tile shows the photo it had last time, then spins off it. Before the first photo ever, it
  glows like the projector's warm lamp instead of a flat color. *(2026-12-23)*
- **Title block,** the standard one: the emblem (`dice.fill`) with a short line, then "Spin". The line says how long ago
  the waiting day was: "7 years ago", "1 year ago", "3 months ago".
- **A tap opens the page on the tile's photo,** standing still; nothing spins until asked. A tile that is still
  loading opens the page spinning. Going back, the tile shows the day the page was on. *(2026-12-23)*
- **Every time the app is opened, the tile spins once** onto a new day, picked by the same rules: at launch and when the
  app comes back from the background, as soon as the tile is on screen. It moves like the page but quicker, about 0.85 s in
  all (0.06 s, 0.45 s and 0.35 s), without haptics. Then the tray stands still. If the app was left on the Spin page, that page and the tile keep their day. *(2026-12-23)*
- From Book, Sky, Reading or Arrange, which show no photo, casting Spin opens the page already spinning. The Book page keeps its reels as a
  picture that stands still.

## Accessibility

- **Reduce Motion:** no spin, on the tile or the page; the new day crossfades in.
- **VoiceOver:** the photo is a button: "Saturday, October 5, 2019, Banff, 41 photos". The tray is hidden from
  VoiceOver; Spin again does its job. After landing, the new day is announced.
- Tile: "Spin: 7 years ago".
- Touch targets are at least 44 pt.

## iPad

The photo is the wall: it fills the page, as on the Home tile, and the tray stands in front of it. Picked over a painted
room with the day's other photos as slides; the old page left most of the screen black. *(2026-12-30)*

- **The photo** fills the page to its edges. The crop follows the largest face, which stays above the tray. Where Immich's
  preview would be stretched, the full-size photo loads after the spin.
- **The tray** is centered at the bottom, up to 624 pt wide, with its front cut off by the edge of the page. The year stands
  a little higher in it than on iPhone, clear of the buttons. In a small window the whole tray stands higher.
- **The beam** crosses the photo, so it is faint and gone halfway up.
- **The date** (48 pt) is at the left: beside the tray on wide pages, above it on tall ones and in narrow windows.
- **Keyboard:** the space bar and the arrow keys spin.
- No paint and no glow, as there is no room around the photo. The spin itself is the same.
