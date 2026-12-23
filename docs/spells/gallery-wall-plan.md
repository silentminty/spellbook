# Plan: gallery wall

Builds what `docs/spells/gallery-wall.md` describes; that document is the source of truth. Do **one task per session**,
in order. Each task ends with: build check, all unit tests, commit on `v1`, report, stop. Test on the simulator with
`Tools/MockServer` only.

## Status

All three tasks are done (2026-12-23). Changed after the owner's first look, and described in `gallery-wall.md`: the wall
is iPad only in People and Palette for now, bigger months hang up to 15 photos with a "+N more" plaque, and Hang it is
gone.

## Where things were at the start

- The wall view is `LivePortraitGalleryWall`, private in `Features/Home/Spells/LivePortraitsView.swift`, with its zoom,
  wake and strip sync. Frames and plaques: `LivePortraitGalleryFrame.swift`. Rules: `Derive/LivePortraits.swift`
  (`LivePortraitWall.layout` skips everything but Live Photos; `LivePortraitScrubMap` ties the wall to the strip).
- The strip: `Features/Home/Spells/MonthStrip.swift`, wrapped for the wall by `LivePortraitsRuler.swift`.
- People: `Features/People/PeopleView.swift`, `PeopleRuler.swift` (stays as it is), `Derive/PersonTimeline.swift`.
- Palette: `Features/Home/Spells/PaletteView.swift`, `PaletteFan.swift`, `PalettePageLayout.swift` (`photoStrip(for:)` is
  the standout and its 4 photos), `Derive/SpellPalette.swift`.

## Tasks

### Task 1: Share the wall
- Move the wall view into its own file, usable by any page: what a frame shows, whether frames wake, what a tap does and
  what is behind the frames come from the page. Live portraits passes what it does today and must not change.
- `LivePortraitWall.layout` takes the photos it is given; the Live Photo filter moves to its caller. Trashed photos are
  still skipped. Existing layouts must come out identical (test it).
- The wall and strip syncing (`LivePortraitScrubMap`, `LivePortraitsRuler`) works for any wall. `MonthStrip`, its ticks and the
  Trips strip do not change.

### Task 2: People wall
- Portrait · Wall switch, the picks on the shared wall, place kept both ways, With… sheet and With · Only, strip, share,
  Viewer. Tests: place kept both ways, filtered hang, subtitle, no switch without picks.

### Task 3: Palette wall
- A pure layout for the painted room: a section per month, frames for 1 to 5 photos, bare months, the end after the current
  month, paint stops. Tests for each.
- Fan · Wall switch, Hang it, the paint behind the shared wall and header, month names, pinned chips, the paint
  dabs, year arrows on the wall. Zoom scales the paint with the frames.
