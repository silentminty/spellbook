# Plan: Bento on iPad, photos first

Builds [home-bento-ipad.md](home-bento-ipad.md), which is the source of truth. **One task per session**, in order. Each ends with swift-format, a commit on
`ipad` and a report that says what wasn't tried.

Only the app changes, no server calls. The iPhone must look and behave exactly as it does now, in both layouts and also on its side. So must Charms on iPad.

## Where things are

- **The page:** `Features/Home/PadBentoView.swift`. `HomeView` shows it on an iPad in regular width.
- **The spots, frames and saved order:** `Derive/PadBento.swift`, tests in `PadBentoTests.swift`.
- **The fan:** `FanStackHero` in `Features/Home/HomeView.swift`. The `phone` page there shows how it is used: `pickedDay`, `viewedID`, `HomeHeader`'s return
  button, `ThisWeekRow`, and `openViewer(…, zoomID:, fromFan: true)`. `HomeData` has the days.
- **The fan's flight to the Viewer:** `Features/Home/FanFlight.swift`; `TileFlight.canFly` in `Features/Home/Spells/TileFlight.swift` allows it only on iPhone.
- **Editing:** `HomeHold.swift`, `Spells/SpellEditChrome.swift`. **Pages out of tiles:** `Table/PadHole.swift`.

## Task 1: The page

- **Pure rules, tested,** in `PadBento`:
  - The ten spots, wide and tall, and the joins of the spec. Test for 1 to 10 tiles that the spots cover all cells once (24 wide, 20 tall).
  - Wide or tall, with the 1000 pt limit.
  - The grid's frames from its width alone, and its height. It no longer fills the window.
  - The sizes of the fan's area, the card and the days, for a window. Test from 744 × 1133 to 1376 × 1032, and a small window such as 700 × 600: nothing overlaps
    or leaves the margins, and the days don't overlap the front card.
  - The first order without Today. `today` in a saved order is an id without a spot now: ignored, and kept in place when saving, as unknown ids already are.
    Change the tests that used Today as a tile.
- **The page:** one scroll view with the header, the fan, the days, "Spells", the grid and Edit. The fan and the days don't depend on `deck.data`.
- **The fan** is `FanStackHero`. Its card is sized by its frame and `maxCardWidth`; pass values that give the spec's card. If it needs a change, its defaults must
  leave the iPhone as it is.
- **The day tiles** are a new view next to the page. They take their days from `HomeData.week`.
- `pickedDay` and `viewedID` work as on the `phone` page, ambient color included. Share small pieces instead of copying them where that is simple.
- **The Viewer** opens from the front card with `zoomID` and `fromFan`. Until Task 2 that is the system's zoom on iPad.
- **Editing keeps working** on a page that scrolls: hold and drag, scrolling along at the edges (`scrolls: true`), hiding, +, Tidy up and VoiceOver's moves. The fan and the days
  don't take touches while editing, and a tap there ends it.
- **Holes keep working** after scrolling. A tile outside the window has no hole, so its page fades out. The All photos button may be scrolled away too.
- `PadTodayTile.swift` isn't used any more. Don't delete the file; say so in the report.
- Check the other specs for sentences that still say iPad's Bento fits the window or doesn't scroll (`home-table-ipad.md` for one).

## Task 2: The flight, pointer and keys

- **The flight on iPad.** `FanFlight` works from the fan to the Viewer and back on iPad in regular width. Open the door for the fan only: tiles on iPad open
  through `PadHole`, so `TileFlight` must stay off there.
  - The fan is left of the middle in a wide window. `FanLean.aside` assumes the middle: the side cards must leave past the edge that is really on their side.
  - The Viewer on iPad must report where its photo is (`arrive(at:)`), also with its iPad layout. If it doesn't in time, it opens as usual, as on iPhone.
  - Back: into the fan where it is now, also after turning the iPad or closing on a photo of another day. When the fan isn't on screen, close as usual.
  - Reduce Motion, "Open tiles with animation" switched off, and a narrow window behave as they do now.
- **Trackpad:** a two-finger sideways swipe on the fan turns it once per swipe; vertical scrolling still scrolls the page. See what the corridor of Years ago today does.
- **Keyboard:** the fan and each day take focus. ← and → turn the fan, Return opens the photo or picks the day. Not while editing.
- **Pointer:** the day tiles lift like the spell tiles do.
- Pure rules, such as where a side card leaves, get tests.

## Task 3: Bento only on iPad

Charms is put away on iPad for now *(2026-12-30)*. Its code stays.

- An iPad always shows Bento, at every window width: this page in regular width, the iPhone's Bento in a narrow window.
- The edit bar on iPad has no Bento · Charms switch. A saved choice of Charms is ignored but kept, so it can come back.
- The iPhone keeps both layouts and its switch, and what it syncs doesn't change.
- Test the rule that picks the layout. Update `home-table-ipad.md`, `home-bento-ipad.md` and 5.2 in `v1-spec.md`.

## Status

- Task 1: built and reviewed on `ipad`. Checks on iPad pending; the unit tests run once after the last task.
- Task 2: implemented on `ipad`. The fan geometry checks passed. Build and iPad checks pending.
- Task 3: not started.
