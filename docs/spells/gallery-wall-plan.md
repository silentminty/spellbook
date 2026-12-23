# Plan: gallery wall and one timeline strip

Builds what `docs/spells/gallery-wall.md` describes; that document is the source of truth. Do **one task per session**,
in order. Each task ends with: build check, all unit tests, commit on `v1`, report, stop. Test on the simulator with
`Tools/MockServer` only.

## Where things are today

- The wall view is `LivePortraitGalleryWall`, private in `Features/Home/Spells/LivePortraitsView.swift`, with its zoom,
  wake and strip sync. Frames and plaques: `LivePortraitGalleryFrame.swift`. Rules: `Derive/LivePortraits.swift`
  (`LivePortraitWall.layout` skips everything but Live Photos; `LivePortraitScrubMap` ties the wall to the strip).
- The strip: `Features/Home/Spells/MonthStrip.swift`; its ticks (`MonthStripTick`, with a yes/no `marked`) and
  `TripStripMap` (which draws up to 6 empty months) in `Derive/TripScene.swift`.
- People: `Features/People/PeopleView.swift`, `PeopleRuler.swift` (+ `PeopleRulerLayoutTests`), `Derive/PersonTimeline.swift`.
- Palette: `Features/Home/Spells/PaletteView.swift`, `PaletteFan.swift`, `PalettePageLayout.swift` (`photoStrip(for:)` is
  the standout and its 4 photos), `Derive/SpellPalette.swift`.

## Tasks

### Task 1: Share the wall and the strip
- Move the wall view into its own file, usable by any page: what a frame shows, whether frames wake, what a tap does and
  what is behind the frames come from the page. Live portraits passes what it does today and must not change.
- `LivePortraitWall.layout` takes the photos it is given; the Live Photo filter moves to its caller. Trashed photos are
  still skipped. Existing layouts must come out identical (test it).
- `MonthStripTick`: the mark carries its color (accent or a given one) instead of yes/no. Trips looks the same.
- One shared rule for ticks with empty months between, used by `TripStripMap` and `LivePortraitScrubMap`. Live portraits gets
  the empty months and the favorite marks. Tests: gaps, the cap of 6, marks, strip and wall positions both ways.

### Task 2: People wall
- Portrait · Wall switch, the picks on the shared wall, place kept both ways, With… sheet and With · Only, strip, share,
  Viewer. Tests: place kept both ways, filtered hang, subtitle, no switch without picks.

### Task 3: People portrait strip (only if the owner approves it)
- `MonthStrip` replaces `PeopleRuler` beside Play; remove the ruler, its layout and tests, and the open-year state in
  `PeopleView`. Tests: strip position to pick and back, marks, months with only videos, Play from the current photo.

### Task 4: Palette wall
- A pure layout for the painted room: a section per month, frames for 1 to 5 photos, bare months, the end after the current
  month, paint stops. Tests for each.
- Fan · Wall switch, Hang it, the paint behind the shared wall and header, month names, pinned chips, the strip with paint
  colors, year arrows on the wall. Zoom scales the paint with the frames.
