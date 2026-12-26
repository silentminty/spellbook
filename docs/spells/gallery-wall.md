# Gallery wall for People and Palette

All mockups, picked and not: [mockup canvases](../mockups/README.md).

Defined 2026-12-23. Owner decisions are dated. Points marked *(default)* were settled without the owner; change them
freely. Adds to `people.md`, `palette.md` and `live-portraits.md`; where they disagree, this document wins.

## What it means

The Live portraits wall becomes a **second view** in two more spells. It never replaces the first one: People still
opens on the full-screen portrait, Palette on the fan. *(2026-12-23)* Mockups: canvas row "Gallery wall — for People and
Palette". The owner picked the People wall as drawn and the **blended** painted room for Palette; the taped edges are
not built. *(2026-12-23)*

## Shared by every wall

- **iPad only for now** in People and Palette: on iPhone the switch crowds the page, so it doesn't show there and
  the pages have one view. Live portraits keeps its wall on both. *(2026-12-23)*
- Same gilt frames, rail, wires, museum labels, spotlight, pinch zoom and sideways scroll as Live portraits. Oldest on
  the left. Live portraits keeps its look and behavior.
- **Only Live portraits wakes.** On the other walls nothing plays; the photo in front gets the spotlight.
- **Tap a frame:** the Viewer. No Step closer here. *(default)*
- The first view is always the one a page opens on; the switch is not remembered between visits. *(default)*
- Only the frames near the screen are drawn. No new endpoints or API-key permissions.
- Reduce Motion: switching views and rehanging crossfade. VoiceOver: frames are buttons in wall order.

## People: Portrait · Wall

- A **Portrait · Wall** switch: at the end of the caption line on Portrait, under the subtitle on the wall, the chosen
  side softly highlighted. *(2026-12-23)* The faces row and All stay on top.
- **What hangs:** the person's picks (`people.md`, "The picks"), not every photo, with a brass plaque for each year.
  Subtitle: "118 portraits on the wall · 2017 to 2026".
- **Switching keeps your place:** the wall opens with the portrait's photo in front, and Portrait shows the photo that was
  in front on the wall. *(default)*
- **Another face** in the row hangs that person's wall; the page stays on the wall. *(default)*
- **With…** opens the constellation as a sheet *(default)*. Once someone is picked, the pill shows their face and name,
  With · Only appears beside it, and the wall rehangs with those picks ("maya with leo", "only maya & leo"). Both views share the filter.
- **Tap:** the Viewer over all of the person's photos (the filtered ones while filtered), as on Portrait.
- **Bottom bar:** back orb, timeline strip, share orb (shares the photo in front).
- No picks (only videos): no switch.

## Palette: Fan · Wall

- A **Fan · Wall** switch at the top left, across from the year arrows. With a month pulled out, the wall opens **at that
  month**. Switching back pulls out the month in front. The separate Hang it button is gone: it did the same as the
  switch. *(2026-12-23)*
- **The chips become the wall paint:** the month's main color is the wall, its second color the line along the bottom, its
  third the base under it. January to December, each month **blending into the next**. The page's header sits on the
  same paint, darkened enough to stay readable.
- **What hangs:** the month's standout photo, large, then more photos from oldest to newest in columns of two. **Bigger
  months hang more:** 5 photos, plus one for every 50 in the month, up to 15; fewer than 5, fewer frames. Favorites
  first, then photos from different days, videos only when there aren't enough photos. The fan keeps its 5.
  *(2026-12-23)*
- **"+673 more"** on a small brass plaque under the month's last column when some didn't fit. Tap: All photos at that
  month. *(2026-12-23)*
- Under the standout: the month's name in the thin display style, "688 photos · 31 favorites", and its paint chip pinned
  to the wall. **Tap the chip:** All photos at that month.
- **A past month with no photos** is bare plaster: "february / Unpainted · no photos". **Months still ahead** are not
  built yet: the wall ends after the current month. *(default)*
- **Tap a frame:** the Viewer over the month's photos, as from the fan's strip.
- **Bottom bar:** back orb, the paint dabs, share orb (the same image as on the fan).

## The timeline sits between the buttons

As in Trips: on every wall the timeline is **in the bottom bar, between the back orb and the trailing orb**.
*(2026-12-23)*

- **People wall:** the `MonthStrip` Live portraits uses, unchanged: the strip and the wall follow each other.
- **Palette wall:** 12 paint dabs, one per month in its main color, the current one bigger with a white outline; a month
  without photos is an empty outline, and months still ahead are dimmed and can't be picked. Tap a dab, or drag along
  them, to walk to that month. One adjustable VoiceOver element, a month at a time.
- **Unchanged:** the ruler under the People portrait (it works; the owner keeps it), and the strips in Trips and Live
  portraits. *(2026-12-23)*
