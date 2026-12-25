# Plan: Years ago today, the redesign

Builds what [years-ago-today.md](years-ago-today.md) describes; that document is the source of truth. iPhone only: iPad keeps
today's page and tile. Do **one task per session**, in order. Each task ends with: swift-format, build check, all unit tests, commit
on `v1`, report, stop. Test on the simulator with `Tools/MockServer` only.

## Where things are

- Page today: `Features/Home/Spells/YearsAgoTodayView.swift`, a `PhotoSectionGrid` (shared with All favorites; don't change it).
- Tile: `Features/Home/Spells/YearsAgoTodayCard.swift`. It also defines `SpellKickerLabelStyle`, which every tile uses.
- Rules: `Spells.yearsAgoTodayPage` and `yearsAgoTodayCover` in `Derive/Spells.swift`; order and swipe direction in
  `Derive/YearsAgoTodayNavigation.swift`; people in `Data/YearsAgoTodayPeopleStore.swift`.
- Route `.yearsAgoToday(dayKey:initialYear:withThisYear:)` in `App/Router.swift`, its page in `App/RootView.swift`, its split on iPad in
  `App/PadRootView.swift`. Opened by `SpellCaster.openYearsAgoToday` (tile, `Table/TableSubjects.swift`) and by the photo page
  (`Router`, `.date`).
- Reuse: `DesignSystem/YearBar.swift`, `BackOrb` and `TimelineOrb` (`App/DialBar.swift`), `HorizontalPan.swift`, the flight into All
  photos (`Features/AllPhotos/PhotoFlight.swift`), the share helper of the other spell pages, `Router.swapPages`.
- To compare: `Derive/WideWorldPath.swift` (pure perspective, tested) and `Features/WideWorld/WideWorldJourney.swift` (a photo that
  travels while the pages change).

## Tasks

| Task | What | What must be true afterwards |
|---|---|---|
| 1. The corridor | Rules and page, opened with an ordinary push | You can walk, jump, open the day's photos and come back. iPad is unchanged |
| 2. The tile | Down the years, in three sizes | Swiping falls a year back or comes out again, Home still scrolls and holding still arranges |
| 3. The flight | Tile to page and back, opening from a photo, docs | No flash or double photo at either end, also when a year was deleted meanwhile |

### Task 1: The corridor

- **Pure rules** in `Derive/YearsCorridor.swift`, `nonisolated`, tested:
  - each year's depth from its gaps (at most five years a gap), and the floor lines with their labels;
  - for a position, every photo's place, size, darkness and opacity, and the front year;
  - where a drag, a tap or the year bar leads, stopping at both ends;
  - which photos to load, and at which size.
- **The page** `YearsCorridorView`. Moving only moves, scales and fades layers that are already there; it must not rebuild the page
  or decode pictures while it moves. Photos far behind use thumbnails.
- **Routes:** `.yearsAgoToday` shows the corridor on iPhone and the grid on iPad. A new route shows the grid on top of the corridor;
  its back target is this spell's emblem, and going back tells the corridor the year. All photos opened from either returns to it.
- Share, All photos with the flight, VoiceOver, Reduce Motion, landscape, one year only, no photos left.
- Tests also for the routes and back targets (`BackTargetTests`, `AllPhotosOnScreenTests`).

### Task 2: The tile

- **Pure rule** for the windows, tested: for a tile size and a position between two years, each window's place, size, corner and
  edge. At a whole year the front one fills the tile exactly, and the windows never reach the words.
- The Bento tile on iPhone in large, wide and small, on `SpellCardShell` with the usual title block. iPad and the other layouts keep the
  fan.
- The swipe uses `HorizontalPan`, as now. Check it against Home's scrolling and against holding to arrange.
- The next older photo is loaded large enough to fill the tile before the swipe, so it doesn't sharpen halfway; the deeper windows
  use thumbnails. A swipe only moves and scales what is there.

### Task 3: The flight

- **Start with the riskiest part:** the photo leaving the tile and landing as the front photo while the pages change, and the way
  back into the tile, which first has to show the year you ended at. Try `WideWorldJourney`'s approach before writing a new one.
- Without a visible tile it is an ordinary push or pop. The swipe from the edge must never leave a photo hanging or a hole in the tile.
- **From the photo page:** the route carries the photo, which hangs in its year instead of the cover (`PhotoSpellsTests`).
- **Docs:** the row in `docs/v1-spec.md` §5.2, and the status at the top of `years-ago-today.md`.
