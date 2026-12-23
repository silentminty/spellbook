# Gallery wall for People and Palette, and one timeline strip

Defined 2026-12-23. Owner decisions are dated. Points marked *(default)* were settled without the owner; change them
freely. Adds to `people.md`, `palette.md` and `live-portraits.md`; where they disagree, this document wins.

## What it means

The Live portraits wall becomes a **second view** in two more spells. It never replaces the first one: People still
opens on the full-screen portrait, Palette on the fan. *(2026-12-23)* Mockups: canvas row "Gallery wall — for People and
Palette". The owner picked the People wall as drawn and the **blended** painted room for Palette; the taped edges are
not built. *(2026-12-23)*

## Shared by every wall

- Same gilt frames, rail, wires, museum labels, spotlight, pinch zoom and sideways scroll as Live portraits. Oldest on
  the left. Live portraits keeps its look and behavior, except for its strip (below).
- **Only Live portraits wakes.** On the other walls nothing plays; the photo in front gets the spotlight.
- **Tap a frame:** the Viewer. No Step closer here. *(default)*
- The first view is always the one a page opens on; the switch is not remembered between visits. *(default)*
- Only the frames near the screen are drawn. No new endpoints or API-key permissions.
- Reduce Motion: switching views and rehanging crossfade. VoiceOver: frames are buttons in wall order.

## People: Portrait · Wall

- A **Portrait · Wall** switch under the name and its subtitle. The faces row and All stay on top.
- **What hangs:** the person's picks (`people.md`, "The picks"), not every photo, with a brass plaque for each year.
  Subtitle: "118 portraits on the wall · 2017 to 2026".
- **Switching keeps your place:** the wall opens with the portrait's photo in front, and Portrait shows the photo that was
  in front on the wall. *(default)*
- **With…** opens the constellation as a sheet *(default)*. Once someone is picked, With · Only appears, and the wall
  rehangs with those picks ("maya with leo", "only maya & leo"). Both views share the filter.
- **Tap:** the Viewer over all of the person's photos (the filtered ones while filtered), as on Portrait.
- **Bottom bar:** back orb, timeline strip, share orb (shares the photo in front).
- No picks (only videos): no switch.

## Palette: Fan · Wall

- A **Fan · Wall** switch at the top left, across from the year arrows. A pulled-out painted month also gets **Hang it**
  beside Open; it opens the wall **at that month**. Switching back pulls out the month in front.
- **The chips become the wall paint:** the month's main color is the wall, its second color the line along the bottom, its
  third the base under it. January to December, each month **blending into the next**. The page's header sits on the
  same paint, darkened enough to stay readable.
- **What hangs:** the month's standout photo, large, then its 4 strip photos in two stacks. Fewer photos, fewer frames.
- Under the standout: the month's name in the thin display style, "688 photos · 31 favorites", and its paint chip pinned
  to the wall. **Tap the chip:** All photos at that month.
- **A past month with no photos** is bare plaster: "february / Unpainted · no photos". **Months still ahead** are not
  built yet: the wall ends after the current month. *(default)*
- **Tap a frame:** the Viewer over the month's photos, as from the fan's strip.
- **Bottom bar:** back orb, timeline strip (instead of the mockup's paint dabs), share orb (the same image as on the fan).

## One timeline strip

The owner likes how the timeline shows in Trips and wants the other spells to match. *(2026-12-23)* Trips and Live portraits
already share `MonthStrip`; now every spell with a timeline uses it, as Trips draws it: a tick per month, a taller labeled
one where a year starts, thick colored marks, the name of the current place above, a fixed marker in the center. Drag,
flick or tap. At most 6 empty months in a row are drawn.

| Where | A mark means | Label |
|---|---|---|
| Trips (unchanged) | a trip | Sicily · Sep 2026 |
| Live portraits | a favorite Live Photo that month | Jul 2024 |
| People, both views | a favorite of the person that month | Jul 2024 |
| Palette wall | the month, in **its own paint color** | Jul 2026 |

- Marks are orange except in Palette. Favorites rather than "has photos", because most months have photos and a strip
  full of orange says nothing. *(default)*
- **Moving:** on a wall, the strip and the wall follow each other, as in Live portraits. On the People portrait, dragging
  flips through the picks. Only Trips snaps to its marks.
- **People portrait** *(proposed, waiting for the owner)*: the strip takes the ruler's place, beside Play. What goes: every
  year fitting on one screen, the counts under the ticks, and opening a year into months. Play always runs from the
  current photo to the newest, and the middle pill always names the year ("Maya in 2024 · 331 ›").
- Years ago today and the Palette fan have no timeline and get none.
- VoiceOver: one adjustable element, a month (or trip) at a time.
