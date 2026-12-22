# All Photos: ideas for a gallery with its own character

The current grid is a strong fast-browse foundation: timeline buckets load on demand, `LazyVStack` virtualizes flattened rows, thumbnail prefetch is bounded, and pinch zoom keeps its asset anchor. These ideas keep that path available and add a more distinctive way to read the library. None depends on faces, GPS, or Live Photos.

## 1. Time Atlas — year chapters with month ribbons (recommended)

**What it looks like**

Instead of opening on an undifferentiated wall of tiles, All Photos opens on a vertical stack of year chapters. Each chapter is a broad pane of smoky glass with a large year, item count, and a twelve-part ribbon of month marks. Filled marks borrow a restrained color from a cached representative thumbhash; empty months remain dim. Opening a year fans out its months as smaller glass cards. Opening a month lands in the existing day grid at that month.

```text
  2026   1,284 photos
  ▰ ▰ ▰ ▰ ▰ ▰ ▰ ▰ ▰ ▰ ▰ ▰
  2025   8,046 photos
  ▰ ▰ ▰ ▰ ▰ ▰ ▰ ▰ ▰ ▰ ▰ ▰
```

**How it works / code**

Build the chapter and month summaries from `TimelineStore.buckets` counts and dates. Reuse the Color of your year ribbon language from `Home/Spells/ColorOfYearCard.swift`; sample at most one already-available thumbhash per month, with the ambient accent as a fallback. A small browse mode around `AllPhotosView.swift` can route month taps through the existing `router.allPhotosMonth` request into `TimelineGrid`. Keep the current grid, zoom picker, pinch, and scrubber as the fast “Mosaic” view. Chapter rows stay lazy and contain only a fixed number of live child views.

**Cost:** M

**Risks:** Adds a navigation step before the day grid, so preserve the scrubber, direct month jumps, and a clearly labeled Mosaic control. Only aggregate bucket metadata on the main actor; do not scan loaded assets or decode images to build ribbons. Make the year and month cards real VoiceOver buttons with counts and dates, and support Reduce Motion with crossfades.

**Settings option?** Yes. It is a good default candidate, with Mosaic as the alternate browse style.

## 2. The Glass Film Leader — make time scrubbing a signature control

**What it looks like**

The right edge becomes a narrow translucent film leader: one calm density trace per time interval, small year notches, and a glowing glass lens that expands beside the finger. The lens keeps the current date treatment but can show a tiny cached thumbnail when one is already in memory. The grid remains visible underneath, so the control feels like a glass instrument laid over the archive.

**How it works / code**

Evolve `TimelineScrubber.swift` and its overlay in `TimelineGrid.swift`. Derive density from each existing bucket’s count, keep drag mapping on bucket metadata, and use existing `onScrub`/`scrub(to:within:)` navigation. A thumbnail is opportunistic and never fetched just for the lens. Keep the 44-point hit region and adjustable VoiceOver action; announce year/month/day as the value at the current zoom.

**Cost:** S–M

**Risks:** A denser visual can clutter the edge or conflict with scroll gestures; keep the trace low contrast at rest and the touch target generous. Do not add thumbnail requests during a drag. Reduce Motion should fade the lens in place rather than scale or bloom it.

**Settings option?** Yes. A simpler year rail can remain available for people who prefer a familiar control.

## 3. Living contact sheet — days as small photo compositions

**What it looks like**

At Days zoom, each day begins with a compact glass date tab, followed by a deliberate contact-sheet composition: one larger lead frame and a tight strip of companion frames. A faint ambient wash ties the group together without putting text directly on photos. Busy days still reveal their remaining images in the same predictable tile order.

**How it works / code**

Change day-row presentation in `GridRows.swift` and `TimelineRowView.swift`, retaining each day’s existing ordered asset IDs, select-all section, and tap-to-open behavior. The first visible frame is the lead; the rest are grouped by fixed-size chunks and virtualized. No face, location, or motion metadata is needed. Use the same `AssetTile` image pipeline and badges.

**Cost:** M

**Risks:** A larger lead tile can lower scan density and complicate drag selection. Limit each live row to a small fixed composition, keep a predictable chronological reading order, and preserve a compact-grid option. VoiceOver should say the date and item count before its photos; Reduce Motion uses no tile rearrangement animation.

**Settings option?** Yes. This is best as an alternate Days presentation, since dense-grid users may prefer the current layout.

## 4. The library colors the glass — ambient tint follows the visible time

**What it looks like**

As the user scrolls, the dark ground quietly shifts toward the palette of the visible photos. A warm sequence picks up amber or rose; a snowy run might move toward blue-white. The glass controls take a restrained edge tint, while the photos and labels remain unchanged and readable.

**How it works / code**

Use the top visible asset already exposed by `RowFrameRegistry.topAsset()` in `TimelineGrid.swift`; derive one or two colors from its thumbhash and update the existing `Ambient` background. Throttle updates to bucket or time-section changes, and crossfade the tint. Do not decode full images or calculate a library-wide palette. The default accent remains when no visible thumbhash is available.

**Cost:** S

**Risks:** Fast tint changes could distract, and bright palettes can reduce contrast. Keep the ground near-black, tint only background and glass strokes, cap saturation, and check text contrast. Under Reduce Motion, use a short static crossfade. VoiceOver behavior is unchanged because the tint is decorative.

**Settings option?** Yes, including an Off choice for a stable dark background.

## Recommendation

Start with **Time Atlas**. It borrows the month-ribbon idea people can learn from the Home spells, gives the whole library a clear visual identity, and uses time data every library already has. It also provides an obvious hierarchy for 30k–100k assets while leaving the current lazy mosaic one tap away for fast scanning and direct photo opening. Add the Film Leader next if the time scrubber needs more personality; treat the contact sheet and adaptive tint as optional polish.
